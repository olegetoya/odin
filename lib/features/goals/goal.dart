import 'dart:math' as math;

import '../../core/day.dart';
import '../../core/record_id.dart';
import '../insights/analytics_widget.dart';
import '../insights/statistics.dart';
import '../trackers/habit_progress.dart';
import '../trackers/tracker.dart';

enum GoalPeriod { week, month }

enum GoalStatus {
  upcoming('Upcoming'),
  active('Active'),
  onTrack('On track'),
  belowTarget('Below target'),
  noData('N/A'),
  unavailable('Source unavailable'),
  achieved('Achieved'),
  expired('Expired');

  const GoalStatus(this.label);
  final String label;
}

typedef GoalTemplate = ({WidgetMeasure measure, String label});

List<GoalTemplate> goalTemplates(WidgetSource source) => [
  for (final (measure, label) in switch ((
    source.general,
    source.tracker?.kind,
  )) {
    (GeneralSource.tasks, _) => [(WidgetMeasure.total, 'Completed tasks')],
    (GeneralSource.taskRate, _) => [
      (WidgetMeasure.rate, 'Task completion rate'),
    ],
    (GeneralSource.perfect, _) => [(WidgetMeasure.total, 'Perfect days')],
    (_, TrackerKind.daily) => [
      (WidgetMeasure.positive, 'Total completions'),
      (WidgetMeasure.rate, 'Completion rate'),
      (WidgetMeasure.bestStreak, 'Streak'),
    ],
    (_, TrackerKind.weekly) => [
      (WidgetMeasure.individualCompletions, 'Total completions'),
      (WidgetMeasure.positive, 'Weekly goals met'),
      (WidgetMeasure.rate, 'Completion rate'),
      (WidgetMeasure.bestStreak, 'Streak'),
    ],
    (_, TrackerKind.duration) => [
      (WidgetMeasure.total, 'Total duration'),
      (WidgetMeasure.average, 'Average duration'),
    ],
    (_, TrackerKind.counter) => [
      (WidgetMeasure.total, 'Total count'),
      (WidgetMeasure.average, 'Average count'),
    ],
    (_, TrackerKind.numeric) => [(WidgetMeasure.average, 'Average value')],
    (_, TrackerKind.rating) => [(WidgetMeasure.average, 'Average rating')],
    (_, TrackerKind.limit) => [
      (WidgetMeasure.total, 'Total consumption'),
      (WidgetMeasure.average, 'Average consumption'),
      (WidgetMeasure.limitRate, 'Within limit'),
      (WidgetMeasure.bestStreak, 'Within-limit streak'),
    ],
    (_, TrackerKind.minimum) => [
      (WidgetMeasure.total, 'Total amount'),
      (WidgetMeasure.average, 'Average amount'),
      (WidgetMeasure.limitRate, 'Target adherence'),
      (WidgetMeasure.bestStreak, 'Target streak'),
    ],
    _ => const <(WidgetMeasure, String)>[],
  })
    (measure: measure, label: label),
];

bool goalAllowsUpper(WidgetSource source, WidgetMeasure measure) =>
    measure == WidgetMeasure.average ||
    measure == WidgetMeasure.total && source.additive && source.general == null;

bool validGoalTarget(
  WidgetSource source,
  WidgetMeasure measure,
  double? target,
) {
  if (target == null || !target.isFinite) return false;
  if (measure.percentage) return target >= 0 && target <= 100;
  if (measure.streak ||
      measure == WidgetMeasure.positive ||
      measure == WidgetMeasure.individualCompletions ||
      measure == WidgetMeasure.total &&
          (source.general != null ||
              source.tracker?.kind == TrackerKind.counter ||
              source.tracker?.unit == TrackerUnit.count)) {
    return target > 0 && target == target.truncateToDouble();
  }
  if (source.tracker?.kind == TrackerKind.duration &&
      measure == WidgetMeasure.average) {
    return target >= 0 && target <= 1440;
  }
  if (source.tracker?.kind == TrackerKind.rating) {
    return target >= 1 && target <= 10;
  }
  if (source.tracker?.kind == TrackerKind.numeric) return true;
  return target >= 0 && (measure != WidgetMeasure.total || target > 0);
}

class Goal {
  Goal({
    String? id,
    required this.sourceId,
    required this.measure,
    required this.target,
    required this.start,
    this.end,
    this.title = '',
    bool upper = false,
    this.period = GoalPeriod.month,
    this.ring = false,
    this.achievedAt,
    this.archivedAt,
    this.finalResult,
    this.legacyReason,
    this.legacyPeriod,
  }) : upper = upper && !measure.percentage && !measure.streak,
       id = id ?? newRecordId();

  final String id, title;
  final String? sourceId;
  final WidgetMeasure measure;
  final double target;
  final DateTime start;
  final DateTime? end, achievedAt, archivedAt;
  final GoalPeriod period;
  final bool upper, ring;
  final GoalResult? finalResult;
  final String? legacyReason;
  final StatsPeriod? legacyPeriod;

  static bool completesEarly(WidgetMeasure measure, {required bool upper}) =>
      !upper &&
      (measure.streak ||
          measure == WidgetMeasure.total ||
          measure == WidgetMeasure.positive ||
          measure == WidgetMeasure.individualCompletions);
  bool get early => completesEarly(measure, upper: upper);
  bool get maintenance => end == null && !early;
  bool get archived => archivedAt != null;

  Goal update(Map<String, Object?> changes) =>
      Goal.parse({...toJson(), ...changes})!;

  Map<String, Object?> toJson() => {
    'id': id,
    'source': sourceId,
    'measure': measure.name,
    'target': target,
    'start': dayKey(start),
    'end': end == null ? null : dayKey(end!),
    'title': title,
    'upper': upper,
    'period': period.name,
    'ring': ring,
    'achievedAt': achievedAt?.toUtc().toIso8601String(),
    'archivedAt': archivedAt?.toUtc().toIso8601String(),
    'result': finalResult?.toJson(),
    'legacyReason': legacyReason,
    'legacyPeriod': legacyPeriod?.name,
  };

  static Goal? parse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], source = raw['source'], target = raw['target'];
    final measure = WidgetMeasure.values
        .where((value) => value.name == raw['measure'])
        .firstOrNull;
    DateTime? date(String key) => DateTime.tryParse(raw[key]?.toString() ?? '');
    final start = date('start');
    final end = date('end');
    final archivedAt = date('archivedAt')?.toLocal();
    final savedResult = GoalResult.parse(raw['result']);
    if (id is! String ||
        (source is! String && (archivedAt == null || savedResult == null)) ||
        target is! num ||
        !target.isFinite ||
        measure == null ||
        start == null ||
        end != null && end.isBefore(start)) {
      return null;
    }
    return Goal(
      id: id,
      sourceId: source is String ? source : null,
      measure: measure,
      target: target.toDouble(),
      start: localDay(start),
      end: end == null ? null : localDay(end),
      title: raw['title'] is String ? raw['title'] as String : '',
      upper: raw['upper'] == true,
      period: raw['period'] == 'week' ? GoalPeriod.week : GoalPeriod.month,
      ring: raw['ring'] == true,
      achievedAt: date('achievedAt')?.toLocal(),
      archivedAt: archivedAt,
      finalResult: savedResult,
      legacyPeriod: StatsPeriod.values
          .where((item) => item.name == raw['legacyPeriod'])
          .firstOrNull,
      legacyReason: raw['legacyReason'] is String
          ? raw['legacyReason'] as String
          : null,
    );
  }

  String titleFor(WidgetSource? source) => title.isNotEmpty
      ? title
      : '${source?.title ?? "Unavailable source"} goal';

  DateSpan range(DateTime today) {
    if (!maintenance) return (start: start, end: end ?? later(start, today));
    final anchor = later(start, today);
    final from = period == GoalPeriod.week
        ? weekStart(anchor)
        : DateTime(anchor.year, anchor.month);
    final to = period == GoalPeriod.week
        ? localDay(from, 6)
        : DateTime(anchor.year, anchor.month + 1, 0);
    return (start: later(start, from), end: to);
  }

  GoalResult evaluate(Statistics stats) {
    if (finalResult case final result? when archived) return result;
    final source = resolveWidgetSource(stats, sourceId);
    final span =
        legacyPeriod?.span(start, stats.first, start) ?? range(stats.today);
    final resultTitle = titleFor(source);
    final unit = source?.unit(measure) ?? '';
    GoalResult result(GoalStatus status, [double? value]) => GoalResult(
      status,
      value,
      span,
      resultTitle,
      unit,
      source?.title ?? 'Source unavailable',
    );
    if (source == null) return result(GoalStatus.unavailable);
    if (stats.today.isBefore(start)) return result(GoalStatus.upcoming);
    final actual = _value(source, stats, span);
    final ended = end != null && stats.today.isAfter(end!);
    if (source.tracker?.archived case final DateTime archived
        when !ended || archived.isBefore(end!)) {
      if (early && achievedAt != null && _meets(actual)) {
        return result(GoalStatus.achieved, actual);
      }
      return result(GoalStatus.unavailable, actual);
    }
    final met = _meets(actual);
    if (met && (early || ended)) return result(GoalStatus.achieved, actual);
    if (ended) return result(GoalStatus.expired, actual);
    if (early) return result(GoalStatus.active, actual);
    return result(
      actual == null
          ? GoalStatus.noData
          : met
          ? GoalStatus.onTrack
          : GoalStatus.belowTarget,
      actual,
    );
  }

  bool wasUsed(Statistics stats) {
    if (achievedAt != null || finalResult != null) return true;
    final source = resolveWidgetSource(stats, sourceId);
    final span = stats.elapsed(
      legacyPeriod?.span(start, stats.first, start) ??
          (start: start, end: end ?? later(start, stats.today)),
    );
    if (source?.tracker case final tracker?) {
      return stats
          .tracker(tracker, span, includeProgress: false)
          .entries
          .isNotEmpty;
    }
    return source != null && stats.taskCounts(span).planned > 0;
  }

  bool _meets(double? value) =>
      value != null && (upper ? value <= target : value >= target);

  double? _value(WidgetSource source, Statistics stats, DateSpan span) {
    final elapsed = stats.elapsed(span);
    if (calendarDays(elapsed) == 0) return null;
    if (source.general == GeneralSource.perfect &&
        stats.taskCounts(elapsed).planned == 0) {
      return null;
    }
    if (source.tracker case final Tracker tracker when measure.streak) {
      if (tracker.kind.threshold) {
        return source.limitStreak(stats, elapsed, best: true);
      }
      final data = stats.tracker(tracker, elapsed, includeProgress: false);
      if (data.entries.isEmpty) return null;
      return HabitProgress.calculate(
        tracker,
        stats.facts.trackers,
        elapsed.end,
        currentDay: stats.today,
        from: elapsed.start,
      ).best.toDouble();
    }
    if (source.tracker case final tracker?
        when measure == WidgetMeasure.positive ||
            measure == WidgetMeasure.individualCompletions) {
      if (stats
          .tracker(tracker, elapsed, includeProgress: false)
          .entries
          .isEmpty) {
        return null;
      }
    }
    return source.value(stats, elapsed, measure, clipWeeklyStart: true);
  }

  Goal reconcile(Statistics stats, DateTime now) {
    if (archived) return this;
    if (legacyPeriod case final period?) {
      final span = period.span(start, stats.first, start);
      return update({
        'start': dayKey(span.start),
        'end': dayKey(span.end),
        'legacyPeriod': null,
      }).reconcile(stats, now);
    }
    final result = evaluate(stats);
    if (legacyReason != null) return archive(result, now);
    if (result.status != GoalStatus.achieved) {
      return achievedAt == null ? this : update({'achievedAt': null});
    }
    final reached = _achievementDay(stats);
    final recorded = achievedAt;
    final at = recorded != null && localDay(recorded) == reached
        ? recorded
        : reached == stats.today && early
        ? now
        : reached;
    if (now.difference(at) >= const Duration(hours: 72)) {
      return update({'achievedAt': at.toIso8601String()}).archive(result, now);
    }
    return recorded == at ? this : update({'achievedAt': at.toIso8601String()});
  }

  DateTime _achievementDay(Statistics stats) {
    if (!early) return localDay(end!, 1);
    final source = resolveWidgetSource(stats, sourceId)!;
    var low = 0;
    var high = math.max(0, calendarDays(stats.elapsed(range(stats.today))) - 1);
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (_meets(
        _value(source, stats, (start: start, end: localDay(start, mid))),
      )) {
        high = mid;
      } else {
        low = mid + 1;
      }
    }
    return localDay(start, low);
  }

  Goal archive(GoalResult result, DateTime now) =>
      update({'archivedAt': now.toIso8601String(), 'result': result.toJson()});
}

class GoalResult {
  const GoalResult(
    this.status,
    this.value,
    this.range,
    this.title,
    this.unit,
    this.sourceTitle,
  );
  final GoalStatus status;
  final double? value;
  final DateSpan range;
  final String title, unit, sourceTitle;

  Map<String, Object?> toJson() => {
    'status': status.name,
    'value': value,
    'start': dayKey(range.start),
    'end': dayKey(range.end),
    'title': title,
    'unit': unit,
    'sourceTitle': sourceTitle,
  };

  static GoalResult? parse(Object? raw) {
    if (raw is! Map) return null;
    final status = GoalStatus.values
        .where((value) => value.name == raw['status'])
        .firstOrNull;
    final start = DateTime.tryParse(raw['start']?.toString() ?? '');
    final end = DateTime.tryParse(raw['end']?.toString() ?? '');
    if (status == null || start == null || end == null) return null;
    return GoalResult(
      status,
      (raw['value'] as num?)?.toDouble(),
      (start: start, end: end),
      raw['title'] as String,
      raw['unit'] as String,
      raw['sourceTitle'] as String,
    );
  }
}
