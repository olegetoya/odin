import 'dart:convert';

import '../../core/day.dart';
import 'task.dart';

enum RepeatPattern {
  daily('Every day'),
  weekly('Weekly'),
  interval('Every N days'),
  cycle('Custom cycle'),
  range('Date range');

  const RepeatPattern(this.label);
  final String label;
}

const weekdayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

int daysBetween(DateTime start, DateTime end) => DateTime.utc(
  end.year,
  end.month,
  end.day,
).difference(DateTime.utc(start.year, start.month, start.day)).inDays;

class RepeatRule {
  const RepeatRule(
    this.pattern,
    this.start, {
    this.end,
    this.count,
    this.weekdays = 0,
    this.interval = 2,
    this.active = 2,
    this.off = 2,
  });

  final RepeatPattern pattern;
  final DateTime start;
  final DateTime? end;
  final int? count;
  final int weekdays, interval, active, off;

  String get label => switch (pattern) {
    RepeatPattern.weekly => [
      for (var index = 0; index < weekdayNames.length; index++)
        if (weekdays & (1 << index) != 0) weekdayNames[index],
    ].join(', '),
    RepeatPattern.interval => 'Every $interval days',
    RepeatPattern.cycle => '$active active / $off off',
    _ => pattern.label,
  };

  bool get valid =>
      start.year >= 1 &&
      start.year <= 9999 &&
      (end == null || !end!.isBefore(start) && end!.year <= 9999) &&
      (count == null || end == null && count! > 0 && count! <= 10000) &&
      switch (pattern) {
        RepeatPattern.weekly => weekdays > 0 && weekdays < 128,
        RepeatPattern.interval => interval >= 2 && interval <= 3660,
        RepeatPattern.cycle =>
          active > 0 && off > 0 && active <= 3660 && off <= 3660,
        RepeatPattern.range => end != null && count == null,
        RepeatPattern.daily => true,
      };

  int through(DateTime day) {
    final length = daysBetween(start, day) + 1;
    if (length <= 0) return 0;
    return switch (pattern) {
      RepeatPattern.daily || RepeatPattern.range => length,
      RepeatPattern.interval => (length - 1) ~/ interval + 1,
      RepeatPattern.cycle =>
        length ~/ (active + off) * active +
            (length % (active + off)).clamp(0, active),
      RepeatPattern.weekly =>
        length ~/
                7 *
                [
                  for (var i = 0; i < 7; i++)
                    if (weekdays & (1 << i) != 0) i,
                ].length +
            [
              for (var i = 0; i < length % 7; i++)
                if (weekdays & (1 << ((start.weekday - 1 + i) % 7)) != 0) i,
            ].length,
    };
  }

  bool occurs(DateTime day) {
    if (day.isBefore(start) || end != null && day.isAfter(end!)) return false;
    final ordinal = through(day);
    return (count == null || ordinal <= count!) &&
        ordinal > through(localDay(day, -1));
  }

  DateTime? get last {
    if (end != null) return end;
    final target = count;
    if (target == null) return null;
    var low = 0, high = daysBetween(start, DateTime(9999, 12, 31));
    if (through(localDay(start, high)) < target) return null;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (through(localDay(start, mid)) < target) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return localDay(start, low);
  }

  bool get bounded => end != null || count != null;
  int? get total => last == null ? null : through(last!);

  DateTime? next(DateTime from) {
    final initial = from.isBefore(start) ? start : from;
    final limit = end ?? DateTime(9999, 12, 31);
    final target = through(localDay(initial, -1)) + 1;
    if (initial.isAfter(limit) ||
        (count != null && target > count!) ||
        through(limit) < target) {
      return null;
    }
    var low = 0, high = daysBetween(initial, limit);
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (through(localDay(initial, mid)) < target) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return localDay(initial, low);
  }

  Map<String, Object?> toJson() => {
    'pattern': pattern.name,
    'start': dayKey(start),
    'end': end == null ? null : dayKey(end!),
    'count': count,
    'weekdays': weekdays,
    'interval': interval,
    'active': active,
    'off': off,
  };

  factory RepeatRule.fromJson(Map<String, dynamic> data) => RepeatRule(
    RepeatPattern.values.byName(data['pattern'] as String),
    DateTime.parse(data['start'] as String),
    end: data['end'] == null ? null : DateTime.parse(data['end'] as String),
    count: data['count'] as int?,
    weekdays: data['weekdays'] as int,
    interval: data['interval'] as int,
    active: data['active'] as int,
    off: data['off'] as int,
  );
}

class TaskSeries {
  TaskSeries(this.data);
  final Map<String, Object?> data;

  String get id => data['series_id'] as String;
  String get version => data['id'] as String;
  String get revision => data['revision'] as String;
  DateTime get from => DateTime.parse(data['effective_day'] as String);
  DateTime? get until => DateTime.tryParse(data['until_day'] as String? ?? '');
  bool get deleted => data['deleted'] == 1;
  RepeatRule get rule => _rule;
  Map<String, Object?> get fields => _fields;

  // Decode once per version so calendar lookups can project each day cheaply.
  late final _rule = RepeatRule.fromJson(
    jsonDecode(data['rule_json'] as String) as Map<String, dynamic>,
  );
  late final _fields = Map<String, Object?>.unmodifiable(
    jsonDecode(data['task_json'] as String) as Map<String, dynamic>,
  );

  String get title => fields['title'] as String;
  String occurrenceId(DateTime day) => '$id@${dayKey(day)}';

  bool covers(DateTime day) =>
      !deleted &&
      !day.isBefore(from) &&
      (until == null || day.isBefore(until!)) &&
      rule.occurs(day);

  DateTime? next(DateTime day) {
    if (deleted || until != null && !day.isBefore(until!)) return null;
    final next = rule.next(day.isBefore(from) ? from : day);
    return next != null && covers(next) ? next : null;
  }

  Task occurrence(DateTime day) => Task({
    'id': occurrenceId(day),
    'day': dayKey(day),
    ...fields,
    'position': 1 << 30,
    'done': 0,
    'series_id': id,
    'source_id': null,
    'moved_to': null,
    'deleted': 0,
    'revision': revision,
  });

  TaskSeries change(Map<String, Object?> values) =>
      TaskSeries({...data, ...values});
}
