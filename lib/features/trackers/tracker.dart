import '../../core/day.dart';

enum TrackerKind {
  daily('Daily habit'),
  weekly('Weekly habit'),
  numeric('Numeric'),
  counter('Counter'),
  duration('Duration'),
  rating('Rating'),
  time('Time'),
  limit('Limit'),
  minimum('Minimum');

  const TrackerKind(this.label);
  final String label;

  bool get habit => this == daily || this == weekly;
  bool get threshold => this == limit || this == minimum;

  bool violatesThreshold(Object? value, num? threshold) =>
      value is num &&
      threshold != null &&
      (this == minimum
          ? value < threshold
          : this == limit && value > threshold);

  String get thresholdViolation =>
      this == minimum ? 'below minimum' : 'over limit';

  bool get checkable => habit;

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
    limit || minimum => [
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
      daily || weekly => value is bool,
      numeric => value is num && value.isFinite,
      counter => value is int && value >= 0,
      duration => value is int && value >= 0 && value <= 1440,
      rating => value is int && value >= 1 && value <= 10,
      time => value is int && value >= 0 && value < 1440,
      limit || minimum =>
        value is num &&
            value.isFinite &&
            value >= 0 &&
            (unit != TrackerUnit.count || value is int),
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

enum TrackerIcon {
  check('circle-check', 'General'),
  star('star', 'General'),
  time('clock', 'General'),
  calendar('calendar', 'General'),
  flag('flag', 'General'),
  target('target', 'General'),
  bookmark('bookmark', 'General'),
  zap('zap', 'General'),
  bell('bell', 'General'),
  shield('shield', 'General'),
  heart('heart', 'General'),
  chartLine('chart-line', 'General'),
  pencil('pencil', 'General'),
  circleHelp('circle-question-mark', 'General'),
  lightbulb('lightbulb', 'General'),
  compass('compass', 'General'),
  fitness('dumbbell', 'Sports'),
  run('route', 'Sports'),
  walk('footprints', 'Sports'),
  bicycle('bike', 'Sports'),
  swimming('waves', 'Sports'),
  yoga('person-standing', 'Sports'),
  gym('biceps-flexed', 'Sports'),
  timer('timer', 'Sports'),
  trophy('trophy', 'Sports'),
  medal('medal', 'Sports'),
  football('goal', 'Sports'),
  activity('activity', 'Sports'),
  hiking('mountain-snow', 'Sports'),
  volleyball('volleyball', 'Sports'),
  racket('disc-3', 'Sports'),
  book('book-open', 'Education'),
  graduation('graduation-cap', 'Education'),
  notebook('notebook', 'Education'),
  calculator('calculator', 'Education'),
  code('code', 'Education'),
  laptop('laptop', 'Education'),
  terminal('terminal', 'Education'),
  languages('languages', 'Education'),
  microscope('microscope', 'Education'),
  flask('flask-conical', 'Education'),
  atom('atom', 'Education'),
  ruler('school', 'Education'),
  presentation('presentation', 'Education'),
  note('file-text', 'Education'),
  library('library', 'Education'),
  sigma('sigma', 'Education'),
  music('music', 'Hobbies'),
  guitar('guitar', 'Hobbies'),
  headphones('headphones', 'Hobbies'),
  games('gamepad-2', 'Hobbies'),
  camera('camera', 'Hobbies'),
  palette('palette', 'Hobbies'),
  paintbrush('paintbrush', 'Hobbies'),
  movie('clapperboard', 'Hobbies'),
  puzzle('puzzle', 'Hobbies'),
  hammer('hammer', 'Hobbies'),
  wrench('wrench', 'Hobbies'),
  garden('flower-2', 'Hobbies'),
  travel('plane', 'Hobbies'),
  chess('chess-knight', 'Hobbies'),
  sewing('scissors', 'Hobbies'),
  camping('tent', 'Hobbies'),
  heartPulse('heart-pulse', 'Health'),
  pill('pill', 'Health'),
  stethoscope('stethoscope', 'Health'),
  brain('brain', 'Health'),
  sleep('moon', 'Health'),
  wake('sunrise', 'Health'),
  weight('weight', 'Health'),
  mood('smile', 'Health'),
  bed('bed', 'Health'),
  eye('eye', 'Health'),
  thermometer('thermometer', 'Health'),
  bandage('bandage', 'Health'),
  hygiene('shower-head', 'Health'),
  blood('droplet', 'Health'),
  medical('cross', 'Health'),
  hearing('ear', 'Health'),
  coffee('coffee', 'Lifestyle'),
  water('glass-water', 'Lifestyle'),
  meal('utensils', 'Lifestyle'),
  apple('apple', 'Lifestyle'),
  sandwich('sandwich', 'Lifestyle'),
  smoking('cigarette', 'Lifestyle'),
  wallet('wallet', 'Lifestyle'),
  cash('banknote', 'Lifestyle'),
  shopping('shopping-cart', 'Lifestyle'),
  bag('shopping-bag', 'Lifestyle'),
  home('house', 'Lifestyle'),
  laundry('shirt', 'Lifestyle'),
  bath('bath', 'Lifestyle'),
  smartphone('smartphone', 'Lifestyle'),
  key('key', 'Lifestyle'),
  cleaning('trash-2', 'Lifestyle'),
  social('users', 'Lifestyle'),
  plants('leaf', 'Lifestyle'),
  pets('paw-print', 'Lifestyle'),
  transit('bus', 'Lifestyle'),
  work('briefcase-business', 'Lifestyle');

  const TrackerIcon(this.asset, this.category);
  final String asset;
  final String category;

  String get label => switch (this) {
    TrackerIcon.check => 'Checkmark',
    TrackerIcon.gym => 'Strength training',
    TrackerIcon.weight => 'Body weight',
    TrackerIcon.note => 'Note',
    _ =>
      name[0].toUpperCase() +
          name
              .substring(1)
              .replaceAllMapped(
                RegExp(r'[A-Z]'),
                (match) => ' ${match[0]!.toLowerCase()}',
              ),
  };

  static TrackerIcon fromId(Object? id) =>
      values.where((icon) => icon.name == id).firstOrNull ?? check;
}

enum TrackerSetting { target, limit }

class TrackerDraft {
  static const defaultTarget = 1;

  const TrackerDraft({
    required this.title,
    required this.kind,
    required this.icon,
    required this.unit,
    required this.start,
    this.target = defaultTarget,
    this.limit,
    this.editedSettings,
  });

  final String title;
  final TrackerKind kind;
  final TrackerIcon icon;
  final TrackerUnit unit;
  final DateTime start;
  final int target;
  final num? limit;
  final Set<TrackerSetting>? editedSettings;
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
    this.archiveGaps = const [],
  });

  final String id;
  final String title;
  final TrackerKind kind;
  final TrackerIcon icon;
  final TrackerUnit unit;
  final DateTime start;
  final DateTime? archived;
  final List<({DateTime archived, DateTime restored})> archiveGaps;
  final String revision;

  bool covers(DateTime day) =>
      !day.isBefore(start) &&
      (archived == null || !day.isAfter(archived!)) &&
      !archiveGaps.any(
        (gap) => day.isAfter(gap.archived) && day.isBefore(gap.restored),
      );

  bool archiveDay(DateTime day) =>
      day == archived || archiveGaps.any((gap) => day == gap.archived);

  bool isMeaningful(Object? value) =>
      value != null &&
      kind.accepts(value, unit) &&
      switch (kind) {
        TrackerKind.daily || TrackerKind.weekly => value == true,
        TrackerKind.time || TrackerKind.duration => true,
        _ => value != 0,
      };
}

class TrackerGoal {
  const TrackerGoal(this.effective, this.target, this.limit);
  final DateTime effective;
  final int target;
  final num? limit;
}

DateTime trackerSettingsDay(
  Tracker tracker,
  DateTime today, {
  bool weekly = false,
}) {
  final day = weekly ? weekStart(today) : localDay(today);
  return day.isBefore(tracker.start) ? tracker.start : day;
}

class DurationSession {
  const DurationSession(this.id, this.startedUtc);

  final String id;
  final DateTime startedUtc;
}

class TrackerEntry {
  const TrackerEntry(this.value);
  final Object? value;
}

const freezePreference = 'streak_freeze_enabled';

bool freezeEnabled(Map<String, int> preferences) =>
    preferences[freezePreference] != 0;

class IllnessPeriod {
  const IllnessPeriod(this.start, this.end, [this.reason, this.legacyBefore]);
  final DateTime start;
  final DateTime? end;
  final String? reason;
  final DateTime? legacyBefore;

  bool contains(DateTime day) =>
      !day.isBefore(start) && (end == null || day.isBefore(end!));

  bool overlaps(DateTime from, DateTime through) =>
      !start.isAfter(through) && (end == null || end!.isAfter(from));
}

class DayConditions {
  const DayConditions(this.frozen, this.legacyProtection);

  final bool frozen, legacyProtection;
  bool get protected => frozen || legacyProtection;
}

class TrackerSnapshot {
  const TrackerSnapshot({
    required this.trackers,
    required this.entries,
    required this.goals,
    this.legacyProtection = const {},
    this.durationSessions = const {},
    this.durationCarry = const {},
    required this.illness,
  });

  final List<Tracker> trackers;
  final Map<String, Map<DateTime, TrackerEntry>> entries;
  final Map<String, List<TrackerGoal>> goals;
  final Set<DateTime> legacyProtection;
  final List<IllnessPeriod> illness;
  final Map<String, DurationSession> durationSessions;
  final Set<String> durationCarry;

  IllnessPeriod? activeFreeze(DateTime day) =>
      illness.where((period) => period.contains(localDay(day))).firstOrNull;

  IllnessPeriod? scheduledFreeze(DateTime day) => illness
      .where((period) => period.start.isAfter(localDay(day)))
      .firstOrNull;

  Object? value(Tracker tracker, DateTime day) =>
      entry(tracker, day)?.value ?? (tracker.kind.checkable ? false : null);

  bool wasUsed(Tracker tracker) =>
      durationCarry.contains(tracker.id) ||
      (entries[tracker.id]?.values.any(
            (entry) => tracker.isMeaningful(entry.value),
          ) ??
          false);

  TrackerEntry? entry(Tracker tracker, DateTime day) =>
      entries[tracker.id]?[localDay(day)];

  TrackerGoal? goal(Tracker tracker, DateTime day) =>
      (goals[tracker.id] ?? const <TrackerGoal>[]).lastWhereOrNull(
        (goal) => !goal.effective.isAfter(day),
      );

  bool protectsMiss(Tracker tracker, DateTime day) =>
      conditions(day).protected && value(tracker, day) != true;

  ({int count, int target, bool neutral, bool eligible}) weeklyHabit(
    Tracker tracker,
    DateTime monday,
    DateTime through,
    DateTime today, {
    DateTime? fromDate,
  }) {
    final sunday = localDay(monday, 6);
    final first = monday.isBefore(tracker.start) ? tracker.start : monday;
    final from = fromDate != null && fromDate.isAfter(first) ? fromDate : first;
    final end = sunday.isAfter(through) ? through : sunday;
    final target = goal(tracker, end)?.target ?? 1;
    var count = 0, capacity = 0, applicable = 0;
    for (var day = from; !day.isAfter(end); day = localDay(day, 1)) {
      if (!tracker.covers(day)) continue;
      applicable++;
      if (value(tracker, day) == true) {
        count++;
        capacity++;
      } else if (!conditions(day).frozen) {
        capacity++;
      }
    }
    final closed = end == sunday && end.isBefore(today) && tracker.covers(end);
    final legacy = illness.any(
      (period) =>
          period.legacyBefore != null &&
          sunday.isBefore(period.legacyBefore!) &&
          period.overlaps(from, end),
    );
    final neutral =
        legacy ||
        closed && count < target && applicable >= target && capacity < target;
    return (
      count: count,
      target: target,
      neutral: neutral,
      eligible: !neutral && (count >= target || closed && applicable >= target),
    );
  }

  DayConditions conditions(DateTime day) {
    final date = localDay(day);
    return DayConditions(
      illness.any((period) => period.contains(date)),
      legacyProtection.contains(date),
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
