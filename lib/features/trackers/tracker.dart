import '../../core/day.dart';

enum TrackerKind {
  boolean('Boolean'),
  daily('Daily habit'),
  weekly('Weekly habit'),
  numeric('Numeric'),
  counter('Counter'),
  duration('Duration'),
  rating('Rating'),
  time('Time'),
  limit('Limit'),
  text('Text');

  const TrackerKind(this.label);
  final String label;

  bool get habit => this == daily || this == weekly;
  bool get checkable => this == boolean || habit;

  List<TrackerUnit> get units => switch (this) {
    numeric => [
      TrackerUnit.unitless,
      TrackerUnit.grams,
      TrackerUnit.kilograms,
      TrackerUnit.milliliters,
      TrackerUnit.liters,
      TrackerUnit.kilometers,
      TrackerUnit.celsius,
    ],
    limit => [
      TrackerUnit.count,
      TrackerUnit.grams,
      TrackerUnit.milligrams,
      TrackerUnit.milliliters,
      TrackerUnit.liters,
    ],
    counter => [TrackerUnit.count],
    duration => [TrackerUnit.minutes],
    _ => [TrackerUnit.unitless],
  };

  bool accepts(Object? value, TrackerUnit unit) {
    if (value == null) return true;
    return switch (this) {
      boolean || daily || weekly => value is bool,
      numeric => value is num && value.isFinite,
      counter => value is int && value >= 0,
      duration => value is int && value >= 0 && value <= 1440,
      rating => value is int && value >= 1 && value <= 10,
      time => value is int && value >= 0 && value < 1440,
      limit =>
        value is num &&
            value.isFinite &&
            value >= 0 &&
            (unit != TrackerUnit.count || value is int),
      text => value is String && value.trim().isNotEmpty,
    };
  }
}

enum TrackerUnit {
  unitless(''),
  count('count'),
  minutes('min'),
  grams('g'),
  milligrams('mg'),
  kilograms('kg'),
  milliliters('mL'),
  liters('L'),
  kilometers('km'),
  celsius('°C');

  const TrackerUnit(this.label);
  final String label;
}

enum TrackerIcon { check, fitness, book, water, sleep, heart, time, note }

enum RestScope {
  tasks('Rest from tasks'),
  tasksAndHabits('Rest from tasks and habits');

  const RestScope(this.label);
  final String label;
}

class TrackerDraft {
  const TrackerDraft({
    required this.title,
    required this.kind,
    required this.icon,
    required this.unit,
    required this.start,
    this.target = 1,
    this.completionXp = 10,
    this.weeklyXp = 25,
    this.limit,
  });

  final String title;
  final TrackerKind kind;
  final TrackerIcon icon;
  final TrackerUnit unit;
  final DateTime start;
  final int target;
  final int completionXp;
  final int weeklyXp;
  final num? limit;

  Map<String, Object?> get defaults => {
    'kind': kind.name,
    'icon': icon.name,
    'unit': unit.name,
    'target': target,
    'completion_xp': completionXp,
    'weekly_xp': weeklyXp,
    'limit_value': limit,
  };
}

class Tracker {
  const Tracker({
    required this.id,
    required this.title,
    required this.kind,
    required this.icon,
    required this.unit,
    required this.start,
    required this.revision,
    this.archived,
  });

  final String id;
  final String title;
  final TrackerKind kind;
  final TrackerIcon icon;
  final TrackerUnit unit;
  final DateTime start;
  final DateTime? archived;
  final String revision;

  bool covers(DateTime day) =>
      !day.isBefore(start) && (archived == null || !day.isAfter(archived!));
}

class TrackerGoal {
  const TrackerGoal(
    this.effective,
    this.target,
    this.completionXp,
    this.weeklyXp,
    this.limit,
  );
  final DateTime effective;
  final int target;
  final int completionXp;
  final int weeklyXp;
  final num? limit;
}

class TrackerEntry {
  const TrackerEntry(this.value);
  final Object? value;
}

const freezePreference = 'streak_freeze_enabled';

bool freezeEnabled(Map<String, int> preferences) =>
    preferences[freezePreference] != 0;

class IllnessPeriod {
  const IllnessPeriod(this.start, this.end, [this.reason]);
  final DateTime start;
  final DateTime? end;
  final String? reason;

  bool contains(DateTime day) =>
      !day.isBefore(start) && (end == null || day.isBefore(end!));

  bool overlaps(DateTime from, DateTime through) =>
      !start.isAfter(through) && (end == null || end!.isAfter(from));
}

class DayConditions {
  const DayConditions(this.rest, this.frozen);

  final RestScope? rest;
  final bool frozen;
  bool get tasksExcused => rest != null;
  bool get dailyHabitsExcused => frozen || rest == RestScope.tasksAndHabits;
  bool get allowsPerfectDay => !tasksExcused && !frozen;
}

class TrackerSnapshot {
  const TrackerSnapshot({
    required this.trackers,
    required this.entries,
    required this.goals,
    required this.restDays,
    required this.illness,
    required this.defaults,
  });

  final List<Tracker> trackers;
  final Map<String, Map<DateTime, TrackerEntry>> entries;
  final Map<String, List<TrackerGoal>> goals;
  final Map<DateTime, RestScope> restDays;
  final List<IllnessPeriod> illness;
  final Map<String, Object?> defaults;

  bool get freezeActive => illness.any((period) => period.end == null);

  Object? value(Tracker tracker, DateTime day) =>
      entry(tracker, day)?.value ?? (tracker.kind.checkable ? false : null);

  TrackerEntry? entry(Tracker tracker, DateTime day) =>
      entries[tracker.id]?[localDay(day)];

  TrackerGoal? goal(Tracker tracker, DateTime day) =>
      (goals[tracker.id] ?? const <TrackerGoal>[]).lastWhereOrNull(
        (goal) => !goal.effective.isAfter(day),
      );

  DayConditions conditions(DateTime day) {
    final date = localDay(day);
    return DayConditions(
      restDays[date],
      illness.any((period) => period.contains(date)),
    );
  }
}

extension<T> on List<T> {
  T? lastWhereOrNull(bool Function(T) test) {
    for (final item in reversed) {
      if (test(item)) return item;
    }
    return null;
  }
}
