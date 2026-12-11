import 'dart:math' as math;

import '../../core/day.dart';
import '../reviews/review_facts.dart';
import '../trackers/habit_progress.dart';
import '../trackers/tracker.dart';

export '../../core/day.dart' show DateSpan;

typedef PointValue = ({DateTime day, double? value});
typedef GoalWeek = ({
  DateTime monday,
  int count,
  int target,
  bool frozen,
  bool eligible,
});
typedef TaskCounts = ({int planned, int completed});

int calendarDays(DateSpan span) {
  DateTime utc(DateTime d) => DateTime.utc(d.year, d.month, d.day);
  return math.max(0, utc(span.end).difference(utc(span.start)).inDays + 1);
}

DateTime earlier(DateTime a, DateTime b) => a.isBefore(b) ? a : b;
DateTime later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;
bool inSpan(DateTime day, DateSpan span) =>
    !day.isBefore(span.start) && !day.isAfter(span.end);

enum StatsPeriod {
  last30('Last 30 days'),
  day('Day'),
  week('Week'),
  month('Month'),
  year('Year'),
  all('All time'),
  custom('Custom range');

  const StatsPeriod(this.label);
  final String label;

  static Iterable<StatsPeriod> get standard =>
      values.where((period) => period != custom);
  String get savedLabel => this == custom ? 'Fixed dates (legacy)' : label;

  DateTime shift(DateTime date, int offset) => switch (this) {
    last30 => localDay(date, offset * 30),
    day => localDay(date, offset),
    week => localDay(weekStart(date), offset * 7),
    month => DateTime(date.year, date.month + offset),
    year => DateTime(date.year + offset),
    _ => date,
  };

  DateSpan span(
    DateTime anchor,
    DateTime first,
    DateTime today, [
    DateSpan? customRange,
  ]) {
    if (this == last30) return (start: localDay(anchor, -29), end: anchor);
    if (this == all) return (start: first, end: today);
    if (this == custom) return customRange ?? (start: today, end: today);
    final start = shift(anchor, 0);
    return (start: start, end: localDay(shift(start, 1), -1));
  }

  ({DateSpan current, DateSpan previous})? comparison(
    DateSpan current,
    DateTime today, {
    bool equalDays = false,
  }) {
    if (this == all || this == custom || current.start.isAfter(today)) {
      return null;
    }
    final start = shift(current.start, -1);
    if (start.year < 1) return null;
    final previous = (start: start, end: localDay(current.start, -1));
    if (!equalDays && !current.end.isAfter(today)) {
      return (current: current, previous: previous);
    }
    final elapsed = math.min(
      calendarDays((start: current.start, end: earlier(current.end, today))),
      calendarDays(previous),
    );
    return (
      current: (
        start: current.start,
        end: localDay(current.start, elapsed - 1),
      ),
      previous: (
        start: previous.start,
        end: localDay(previous.start, elapsed - 1),
      ),
    );
  }
}

class Statistics {
  Statistics(this.facts, DateTime now) : today = localDay(now), asOf = now;
  final ReviewFacts facts;
  final DateTime today, asOf;
  final _days = <DateTime, DayReviewSummary>{};
  final _taskCounts = <DateSpan, TaskCounts>{};
  final _totals = <DateSpan, PeriodStatistics>{};
  final _trackers = <(String, DateSpan, bool, bool), TrackerStatistics>{};
  final _orderedEntries = <String, List<MapEntry<DateTime, TrackerEntry>>>{};

  static final _snapshots = Expando<Statistics>();
  factory Statistics.cached(ReviewFacts facts, DateTime now) {
    final prior = _snapshots[facts];
    if (prior != null && prior.today == localDay(now)) return prior;
    return _snapshots[facts] = Statistics(facts, now);
  }

  late final first = [
    today,
    ...facts.tasks.firstCandidates,
    ...facts.history.daily.keys,
    ...facts.history.weekly.keys,
    for (final tracker in facts.trackers.trackers) tracker.start,
    if (facts.history.firstUse != null) facts.history.firstUse!,
  ].reduce(earlier);

  DateSpan elapsed(DateSpan range) =>
      (start: range.start, end: earlier(today, range.end));
  DayReviewSummary day(DateTime date) =>
      _days.putIfAbsent(date, () => facts.on(date));

  TaskCounts taskCounts(DateSpan range) => _taskCounts.putIfAbsent(range, () {
    var planned = 0, completed = 0;
    final span = elapsed(range);
    final dates = facts.tasks.between(span.start, span.end);
    final length = calendarDays(span);
    final selected = length < dates.length
        ? Iterable<DateTime>.generate(
            length,
            (offset) => localDay(span.start, offset),
          )
        : dates.keys.where((date) => inSpan(date, span));
    for (final date in selected) {
      final entries = dates[date] ?? const [];
      planned += entries.length;
      completed += entries.where((task) => task.done).length;
    }
    return (planned: planned, completed: completed);
  });

  PeriodStatistics totals(DateSpan range) => _totals.putIfAbsent(range, () {
    final span = elapsed(range);
    var planned = 0,
        completed = 0,
        covered = 0,
        perfect = 0,
        plannedDays = 0,
        habits = 0,
        habitsDone = 0,
        expected = 0,
        reports = 0,
        requiredReports = 0;
    final weekdays = List.generate(7, (_) => (planned: 0, completed: 0));
    for (
      var date = later(first, span.start);
      !date.isAfter(span.end);
      date = localDay(date, 1)
    ) {
      final summary = day(date);
      final condition = facts.trackers.conditions(date);
      final count = summary.tasks.length;
      final done = summary.completeTasks;
      planned += count;
      completed += done;
      if (summary.hasData || condition.frozen) {
        covered++;
      }
      if (count > 0) plannedDays++;
      if (summary.status(today, facts.history.firstUse) == DayStatus.perfect) {
        perfect++;
      }
      final required =
          summary.reviewRequired &&
          !date.isBefore(facts.history.firstUse ?? first);
      if (required) expected++;
      if (summary.completed) {
        reports++;
        if (required) requiredReports++;
      }
      habits += summary.requiredHabits.length;
      habitsDone += summary.requiredHabits
          .where((t) => facts.trackers.value(t, date) == true)
          .length;
      final previous = weekdays[date.weekday - 1];
      weekdays[date.weekday - 1] = (
        planned: previous.planned + count,
        completed: previous.completed + done,
      );
    }
    final weekly = [
      for (final item in facts.trackers.trackers)
        if (item.kind == TrackerKind.weekly)
          ...tracker(item, span, includeProgress: false).weeks,
    ].where((week) => week.eligible).toList();
    return PeriodStatistics(
      tasks: (planned: planned, completed: completed),
      weekdays: weekdays,
      days: calendarDays(span),
      covered: covered,
      plannedDays: plannedDays,
      perfect: perfect,
      dailyDue: habits,
      dailyDone: habitsDone,
      expectedReports: expected,
      reports: reports,
      requiredReports: requiredReports,
      weeklyDue: weekly.length,
      weeklyMet: weekly.where((week) => week.count >= week.target).length,
    );
  });

  TrackerStatistics tracker(
    Tracker tracker,
    DateSpan range, {
    bool includeProgress = true,
    bool clipWeeklyStart = false,
  }) => _trackers.putIfAbsent(
    (tracker.id, range, includeProgress, clipWeeklyStart),
    () {
      final span = (
        start: later(range.start, tracker.start),
        end: earlier(earlier(today, range.end), tracker.archived ?? today),
      );
      final raw =
          facts.trackers.entries[tracker.id] ??
          const <DateTime, TrackerEntry>{};
      final ordered = _orderedEntries.putIfAbsent(
        tracker.id,
        () =>
            raw.entries.where((row) => row.value.value != null).toList()
              ..sort((a, b) => a.key.compareTo(b.key)),
      );
      final entries = [
        for (
          var i = _lowerBound(ordered, span.start);
          i < ordered.length && !ordered[i].key.isAfter(span.end);
          i++
        )
          if (tracker.covers(ordered[i].key))
            (day: ordered[i].key, value: ordered[i].value.value!),
      ];
      var eligible = calendarDays(span);
      for (final gap in tracker.archiveGaps) {
        eligible -= calendarDays((
          start: later(span.start, localDay(gap.archived, 1)),
          end: earlier(span.end, localDay(gap.restored, -1)),
        ));
      }
      final positive = entries.where((e) => e.value == true).length;
      if (tracker.kind == TrackerKind.daily) {
        for (var d = span.start; !d.isAfter(span.end); d = localDay(d, 1)) {
          if (tracker.covers(d) && facts.trackers.protectsMiss(tracker, d)) {
            eligible--;
          }
        }
      }
      final weeks = <GoalWeek>[];
      if (tracker.kind == TrackerKind.weekly && eligible > 0) {
        for (
          var monday = weekStart(span.start);
          !monday.isAfter(span.end);
          monday = localDay(monday, 7)
        ) {
          final outcome = facts.trackers.weeklyHabit(
            tracker,
            monday,
            span.end,
            today,
            fromDate: clipWeeklyStart ? span.start : null,
          );
          weeks.add((
            monday: monday,
            count: outcome.count,
            target: outcome.target,
            frozen: outcome.neutral,
            eligible: outcome.eligible,
          ));
        }
      }
      final numeric = [
        for (final e in entries)
          if (e.value is num) (day: e.day, value: (e.value as num).toDouble()),
      ];
      final hasProgress =
          includeProgress &&
          tracker.kind.habit &&
          !span.end.isBefore(tracker.start);
      return TrackerStatistics(
        tracker: tracker,
        span: span,
        entries: entries,
        numbers: numeric,
        weeks: weeks,
        eligible: eligible,
        positive: positive,
        progress: hasProgress
            ? HabitProgress.calculate(tracker, facts.trackers, span.end)
            : null,
      );
    },
  );

  List<PointValue> rolling(Tracker tracker, DateSpan span, int days) {
    final series = this.tracker(tracker, (
      start: localDay(span.start, 1 - days),
      end: span.end,
    )).numbers;
    return rollingMean(series, days).where((p) => inSpan(p.day, span)).toList();
  }
}

int _lowerBound(List<MapEntry<DateTime, TrackerEntry>> entries, DateTime day) {
  var start = 0, end = entries.length;
  while (start < end) {
    final middle = (start + end) ~/ 2;
    if (entries[middle].key.isBefore(day)) {
      start = middle + 1;
    } else {
      end = middle;
    }
  }
  return start;
}

class PeriodStatistics {
  const PeriodStatistics({
    required this.tasks,
    required this.weekdays,
    required this.days,
    required this.covered,
    required this.plannedDays,
    required this.perfect,
    required this.dailyDue,
    required this.dailyDone,
    required this.expectedReports,
    required this.reports,
    required this.requiredReports,
    required this.weeklyDue,
    required this.weeklyMet,
  });
  final TaskCounts tasks;
  final List<TaskCounts> weekdays;
  final int days,
      covered,
      plannedDays,
      perfect,
      dailyDue,
      dailyDone,
      weeklyDue,
      weeklyMet,
      expectedReports,
      reports,
      requiredReports;
  double? get completion => fraction(tasks.completed, tasks.planned);
  double? get adherence =>
      fraction(dailyDone + weeklyMet, dailyDue + weeklyDue);
  double? get reportCoverage => fraction(requiredReports, expectedReports);
}

double? fraction(int numerator, int denominator) =>
    denominator == 0 ? null : numerator / denominator;

class TrackerStatistics {
  TrackerStatistics({
    required this.tracker,
    required this.span,
    required this.entries,
    required this.numbers,
    required this.weeks,
    required this.eligible,
    required this.positive,
    required this.progress,
  });
  final Tracker tracker;
  final DateSpan span;
  final List<({DateTime day, Object value})> entries;
  final List<({DateTime day, double value})> numbers;
  final List<GoalWeek> weeks;
  final int eligible, positive;
  final HabitProgress? progress;
  late final sum = numbers.fold(0.0, (n, item) => n + item.value);
  double? get average => numbers.isEmpty ? null : sum / numbers.length;
  late final double? minimum = numbers.isEmpty
      ? null
      : numbers.map((n) => n.value).reduce(math.min);
  late final double? maximum = numbers.isEmpty
      ? null
      : numbers.map((n) => n.value).reduce(math.max);
}

List<PointValue> rollingMean(
  List<({DateTime day, double value})> sorted,
  int days,
) {
  var sum = 0.0, left = 0;
  return [
    for (var i = 0; i < sorted.length; i++)
      (() {
        final point = sorted[i];
        final cutoff = localDay(point.day, 1 - days);
        sum += point.value;
        while (sorted[left].day.isBefore(cutoff)) {
          sum -= sorted[left++].value;
        }
        return (day: point.day, value: sum / (i - left + 1));
      })(),
  ];
}

double? circularTime(Iterable<double> minutes) {
  var x = 0.0, y = 0.0, n = 0;
  for (final minute in minutes) {
    final radians = minute * 2 * math.pi / 1440;
    x += math.cos(radians);
    y += math.sin(radians);
    n++;
  }
  if (n == 0 || math.sqrt(x * x + y * y) / n < .000001) return null;
  return (math.atan2(y, x) * 1440 / (2 * math.pi) + 1440) % 1440;
}
