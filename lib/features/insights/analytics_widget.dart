import '../../app/adaptive_card_layout.dart';

import 'dart:convert';
import 'dart:math' as math;

import '../../core/record_id.dart';
import '../../core/day.dart' show localDay;
import '../trackers/tracker.dart';
import '../goals/goal.dart';
import '../trackers/habit_progress.dart';
import 'statistics.dart';

enum WidgetView {
  metric('Single value'),
  line('Line chart'),
  bar('Bar chart'),
  distribution('Distribution'),
  comparison('Period comparison'),
  goal('Goal progress'),
  board('Activity Board');

  const WidgetView(this.label);
  final String label;
  bool get trend => this == line || this == bar;
}

enum WidgetMeasure {
  total('Total'),
  average('Average'),
  minimum('Minimum'),
  maximum('Maximum'),
  latest('Last recorded value'),
  count('Number of records'),
  positive('Completions'),
  individualCompletions('Total completions'),
  rate('Completion rate'),
  currentStreak('Current streak'),
  bestStreak('Best streak'),
  limitRate('Within limit'),
  violations('Limit violations');

  const WidgetMeasure(this.label);
  final String label;
  bool get rawEquivalent =>
      const {total, average, minimum, maximum, latest}.contains(this);
  bool get streak => this == currentStreak || this == bestStreak;
  bool get percentage => this == rate || this == limitRate;
}

enum WidgetGrouping {
  auto('Auto'),
  day('Day'),
  week('Week'),
  month('Month'),
  year('Year');

  const WidgetGrouping(this.label);
  final String label;
}

enum GeneralSource {
  taskRate('Task completion'),
  tasks('Completed tasks'),
  habitRate('Habit adherence'),
  perfect('Perfect days'),
  coverage('Data coverage'),
  reports('Report consistency');

  const GeneralSource(this.label);
  final String label;
  String get id => 'general:$name';
}

class WidgetSource {
  const WidgetSource.general(this.general) : tracker = null;
  const WidgetSource.tracker(this.tracker) : general = null;

  final GeneralSource? general;
  final Tracker? tracker;
  String get id => general?.id ?? 'tracker:${tracker!.id}';
  String get title => general?.label ?? tracker!.title;

  List<WidgetView> get views {
    final kind = tracker?.kind;
    final taskChart =
        general == GeneralSource.tasks || general == GeneralSource.taskRate;
    final numeric = kind != null && !kind.habit && kind != TrackerKind.time;
    return [
      WidgetView.metric,
      if (taskChart || numeric || kind == TrackerKind.time) WidgetView.line,
      if (taskChart || numeric) WidgetView.bar,
      if (numeric) WidgetView.distribution,
      if (kind != TrackerKind.time) WidgetView.comparison,
      if (taskChart ||
          general == GeneralSource.perfect ||
          kind != null && kind != TrackerKind.time)
        WidgetView.board,
    ];
  }

  // The built-in Activity board also offers daily habits, reports and time.
  bool get supportsActivityBoard =>
      tracker != null || (general != null && general != GeneralSource.coverage);

  bool get additive => switch (tracker?.kind) {
    TrackerKind.counter ||
    TrackerKind.duration ||
    TrackerKind.limit ||
    TrackerKind.minimum => true,
    null => general == GeneralSource.tasks,
    _ => false,
  };

  List<WidgetMeasure> measures(WidgetView view) {
    final kind = tracker?.kind;
    if (view.trend && kind != null) {
      return [
        if (additive) WidgetMeasure.total,
        WidgetMeasure.average,
        if (kind != TrackerKind.time) ...[
          WidgetMeasure.minimum,
          WidgetMeasure.maximum,
        ],
        if (kind == TrackerKind.numeric || kind == TrackerKind.time)
          WidgetMeasure.latest,
      ];
    }
    return switch (kind) {
      null => [
        if (general == GeneralSource.taskRate ||
            general == GeneralSource.habitRate ||
            general == GeneralSource.reports)
          WidgetMeasure.rate
        else
          WidgetMeasure.total,
      ],
      TrackerKind.time => [WidgetMeasure.average, WidgetMeasure.latest],
      TrackerKind.daily || TrackerKind.weekly => [
        WidgetMeasure.rate,
        WidgetMeasure.positive,
        if (kind == TrackerKind.weekly) WidgetMeasure.individualCompletions,
        if (view == WidgetView.metric) ...[
          WidgetMeasure.currentStreak,
          WidgetMeasure.bestStreak,
        ],
      ],
      _ => [
        if (additive) WidgetMeasure.total,
        WidgetMeasure.average,
        WidgetMeasure.minimum,
        WidgetMeasure.maximum,
        WidgetMeasure.latest,
        if (kind.threshold != true) WidgetMeasure.count,
        if (kind.threshold == true) ...[
          WidgetMeasure.limitRate,
          WidgetMeasure.violations,
          if (view == WidgetView.metric) ...[
            WidgetMeasure.currentStreak,
            WidgetMeasure.bestStreak,
          ],
        ],
      ],
    };
  }

  String measureLabel(WidgetMeasure measure) =>
      switch ((tracker?.kind, measure)) {
        (TrackerKind.weekly, WidgetMeasure.positive) => 'Weekly goals met',
        (TrackerKind.daily, WidgetMeasure.positive) => 'Total completions',
        (TrackerKind.time, WidgetMeasure.average) => 'Average time',
        (TrackerKind.time, WidgetMeasure.latest) => 'Last recorded time',
        (TrackerKind.minimum, WidgetMeasure.limitRate) => 'Target adherence',
        (TrackerKind.minimum, WidgetMeasure.violations) => 'Target violations',
        _ => measure.label,
      };

  bool compatibleSeries(Tracker other) {
    final item = tracker;
    return item != null &&
        item.id != other.id &&
        item.kind == other.kind &&
        item.unit == other.unit &&
        !item.kind.checkable;
  }

  bool isDuration(WidgetMeasure measure) =>
      unit(measure) == TrackerUnit.minutes.label &&
      tracker?.kind == TrackerKind.duration;

  String unit(WidgetMeasure measure) {
    if (measure.percentage) return '%';
    if (measure == WidgetMeasure.count) return 'records';
    if (tracker?.kind == TrackerKind.rating) return 'rating';
    if (measure == WidgetMeasure.violations) return 'violations';
    final kind = tracker?.kind;
    if (measure == WidgetMeasure.currentStreak ||
        measure == WidgetMeasure.bestStreak) {
      return kind == TrackerKind.weekly ? 'weeks' : 'days';
    }
    if (measure == WidgetMeasure.individualCompletions) return 'marks';
    if (kind == TrackerKind.weekly) return 'goals';
    if (kind?.checkable == true) return 'marks';
    return tracker?.unit.label ??
        (general == GeneralSource.tasks ? 'tasks' : 'days');
  }

  double? limitStreak(Statistics stats, DateSpan range, {required bool best}) {
    final item = tracker!;
    final facts = stats.facts.trackers;
    final start = later(range.start, item.start);
    final end = earlier(
      earlier(range.end, stats.today),
      item.archived ?? stats.today,
    );
    var recorded = false;
    var current = 0;
    var longest = 0;
    for (var date = start; !date.isAfter(end); date = localDay(date, 1)) {
      final value = facts.entry(item, date)?.value;
      final limit = facts.goal(item, date)?.limit;
      if (value is num && limit != null) {
        recorded = true;
        current = item.kind.violatesThreshold(value, limit) ? 0 : current + 1;
        longest = math.max(current, longest);
      } else if (date != stats.today || limit == null) {
        current = 0;
      }
    }
    return recorded ? (best ? longest : current).toDouble() : null;
  }

  double? value(
    Statistics stats,
    DateSpan span,
    WidgetMeasure measure, {
    bool clipWeeklyStart = false,
  }) {
    final item = tracker;
    if (item == null) {
      if (general == GeneralSource.tasks) {
        final tasks = stats.taskCounts(span);
        return tasks.planned == 0 ? null : tasks.completed.toDouble();
      }
      if (general == GeneralSource.taskRate) {
        final tasks = stats.taskCounts(span);
        return _percent(fraction(tasks.completed, tasks.planned));
      }
      final data = stats.totals(span);
      return switch (general!) {
        GeneralSource.taskRate => null,
        GeneralSource.habitRate => _percent(data.adherence),
        GeneralSource.perfect => data.perfect.toDouble(),
        GeneralSource.coverage => data.covered.toDouble(),
        GeneralSource.reports => _percent(data.reportCoverage),
        GeneralSource.tasks => null,
      };
    }
    if (measure == WidgetMeasure.currentStreak) {
      final anchor = earlier(span.end, stats.today);
      if (span.start.isAfter(anchor) || anchor.isBefore(item.start)) {
        return null;
      }
      if (item.kind.threshold) {
        if (!item.covers(anchor)) return null;
        return limitStreak(stats, (
          start: item.start,
          end: anchor,
        ), best: false);
      }
      return HabitProgress.calculate(
        item,
        stats.facts.trackers,
        anchor,
        currentDay: stats.today,
      ).current.toDouble();
    }
    final data = stats.tracker(
      item,
      span,
      clipWeeklyStart: clipWeeklyStart,
      includeProgress:
          measure == WidgetMeasure.currentStreak ||
          measure == WidgetMeasure.bestStreak,
    );
    switch (measure) {
      case WidgetMeasure.total:
        return data.numbers.isEmpty ? null : data.sum;
      case WidgetMeasure.average:
        return item.kind == TrackerKind.time
            ? circularTime(data.numbers.map((entry) => entry.value))
            : data.average;
      case WidgetMeasure.minimum:
        return data.minimum;
      case WidgetMeasure.maximum:
        return data.maximum;
      case WidgetMeasure.latest:
        return data.numbers.lastOrNull?.value;
      case WidgetMeasure.count:
        return data.eligible == 0 ? null : data.entries.length.toDouble();
      case WidgetMeasure.currentStreak:
        return null;
      case WidgetMeasure.individualCompletions:
        return data.eligible == 0 ? null : data.positive.toDouble();
      case WidgetMeasure.bestStreak:
        if (item.kind.threshold) {
          return limitStreak(stats, span, best: true);
        }
        return data.eligible == 0
            ? null
            : HabitProgress.calculate(
                item,
                stats.facts.trackers,
                earlier(span.end, stats.today),
                currentDay: stats.today,
                from: span.start,
              ).best.toDouble();
      case WidgetMeasure.rate:
      case WidgetMeasure.positive:
        final weeks = data.weeks.where((week) => week.eligible);
        final (done, due) = item.kind == TrackerKind.weekly
            ? (weeks.where((w) => w.count >= w.target).length, weeks.length)
            : (data.positive, data.eligible);
        return measure == WidgetMeasure.positive
            ? (due == 0 ? null : done.toDouble())
            : _percent(fraction(done, due));
      case WidgetMeasure.violations:
      case WidgetMeasure.limitRate:
        var evaluated = 0, violations = 0;
        for (final entry in data.numbers) {
          final limit = stats.facts.trackers.goal(item, entry.day)?.limit;
          if (limit == null) continue;
          evaluated++;
          if (item.kind.violatesThreshold(entry.value, limit)) violations++;
        }
        if (evaluated == 0) return null;
        return measure == WidgetMeasure.violations
            ? violations.toDouble()
            : _percent(fraction(evaluated - violations, evaluated));
    }
  }

  static double? _percent(double? rate) => rate == null ? null : rate * 100;
}

WidgetSource? resolveWidgetSource(Statistics stats, String? id) {
  if (id == null) return null;
  for (final source in GeneralSource.values) {
    if (source.id == id) return WidgetSource.general(source);
  }
  for (final tracker in stats.facts.trackers.trackers) {
    if ('tracker:${tracker.id}' == id) return WidgetSource.tracker(tracker);
  }
  return null;
}

typedef ComparisonMetric = ({String sourceId, WidgetMeasure measure});

typedef SnapshotSeries = ({String label, List<double?> values});
typedef SnapshotComparison = ({
  String label,
  String unit,
  double? current,
  double? previous,
});

class AnalyticsWidgetDefinition {
  AnalyticsWidgetDefinition({
    String? id,
    required this.sourceId,
    required this.view,
    required this.measure,
    this.title = '',
    this.presetKey,
    this.period,
    this.range,
    this.grouping = WidgetGrouping.auto,
    this.rolling,
    this.goal,
    this.upperLimit = false,
    this.compareTrackerId,
    this.showLimit = false,
    this.ring = false,
    this.metricComparison = false,
    this.bins,
    this.comparisonMetrics = const [],
    this.percentChange = false,
    this.runningTotal = false,
    this.linkedGoal,
  }) : id = id ?? newRecordId();

  final String id, sourceId, title;
  final String? presetKey;
  final WidgetView view;
  final WidgetMeasure measure;
  final StatsPeriod? period;
  final DateSpan? range;
  final WidgetGrouping grouping;
  final int? rolling;
  final double? goal;
  final bool upperLimit, showLimit, ring, metricComparison;
  final String? compareTrackerId;
  final int? bins;
  final List<ComparisonMetric> comparisonMetrics;
  final bool percentChange;
  final bool runningTotal;
  final Goal? linkedGoal;

  String displayTitle(WidgetSource? source) {
    if (title.isNotEmpty) return title;
    if (source == null) return 'Source unavailable';
    if (view == WidgetView.goal) return '${source.title} goal';
    if (source.general != null) return source.title;
    final label = switch (view) {
      WidgetView.distribution || WidgetView.board => view.label,
      WidgetView.line when runningTotal => 'Running total',
      WidgetView.line || WidgetView.bar => 'Value over time',
      _ => source.measureLabel(measure),
    };
    return '${source.title} · $label';
  }

  bool referencesTracker(String id) =>
      sourceId == 'tracker:$id' ||
      compareTrackerId == id ||
      comparisonMetrics.any((metric) => metric.sourceId == 'tracker:$id');

  AnalyticsWidgetDefinition? withoutTracker(String id) {
    if (!referencesTracker(id)) return this;
    final removed = 'tracker:$id';
    final rows = comparisonMetrics
        .where((row) => row.sourceId != removed)
        .toList();
    final json = toJson();
    if (sourceId == removed) {
      if (view != WidgetView.comparison || rows.isEmpty) return null;
      final first = rows.removeAt(0);
      json['source'] = first.sourceId;
      json['measure'] = first.measure.name;
      json.remove('galleryPreset');
    }
    if (compareTrackerId == id) json['compareTracker'] = null;
    json['comparisonMetrics'] = [
      for (final row in rows)
        {'source': row.sourceId, 'measure': row.measure.name},
    ];
    return parse(json);
  }

  DateSpan resolve(Statistics stats, DateSpan follow) =>
      period?.span(stats.today, stats.first, stats.today, range) ?? follow;

  Map<String, Object?> toJson() => {
    'version': 1,
    'id': id,
    'source': sourceId,
    'view': view.name,
    'measure': measure.name,
    'title': title,
    if (presetKey != null) 'galleryPreset': presetKey,
    'period': period?.name,
    'start': range?.start.toIso8601String(),
    'end': range?.end.toIso8601String(),
    'grouping': grouping.name,
    'rolling': rolling,
    'goal': goal,
    'upperLimit': upperLimit,
    'compareTracker': compareTrackerId,
    'showLimit': showLimit,
    'ring': ring,
    'metricComparison': metricComparison,
    'bins': bins,
    'comparisonMetrics': [
      for (final item in comparisonMetrics)
        {'source': item.sourceId, 'measure': item.measure.name},
    ],
    'percentChange': percentChange,
    if (runningTotal) 'runningTotal': true,
  };

  static AnalyticsWidgetDefinition? parse(Object? json) {
    if (json is! Map || json['version'] != 1) return null;
    final id = json['id'], source = json['source'];
    final view = WidgetView.values
        .where((v) => v.name == json['view'])
        .firstOrNull;
    final measure = WidgetMeasure.values
        .where((m) => m.name == json['measure'])
        .firstOrNull;
    final period = StatsPeriod.values
        .where((p) => p.name == json['period'])
        .firstOrNull;
    final start = json['start'], end = json['end'];
    final from = start is String ? DateTime.tryParse(start) : null;
    final to = end is String ? DateTime.tryParse(end) : null;
    final goal = json['goal'];
    if (id is! String ||
        source is! String ||
        view == null ||
        measure == null ||
        (json['period'] != null && period == null) ||
        (period == StatsPeriod.custom &&
            (from == null || to == null || to.isBefore(from))) ||
        (view == WidgetView.goal &&
            (goal is! num || !goal.isFinite || goal <= 0))) {
      return null;
    }
    return AnalyticsWidgetDefinition(
      id: id,
      sourceId: source,
      view: view,
      measure: measure,
      period: period,
      title: json['title'] is String ? json['title'] as String : '',
      presetKey: json['galleryPreset'] is String
          ? json['galleryPreset'] as String
          : null,
      range: from == null || to == null ? null : (start: from, end: to),
      grouping:
          WidgetGrouping.values
              .where((g) => g.name == json['grouping'])
              .firstOrNull ??
          WidgetGrouping.auto,
      rolling: [7, 30, 90].contains(json['rolling'])
          ? json['rolling'] as int
          : null,
      goal: goal is num ? goal.toDouble() : null,
      upperLimit: json['upperLimit'] == true,
      compareTrackerId: json['compareTracker'] is String
          ? json['compareTracker'] as String
          : null,
      showLimit: json['showLimit'] == true,
      ring: json['ring'] == true,
      metricComparison: json['metricComparison'] == true,
      bins: [4, 8, 12, 16].contains(json['bins']) ? json['bins'] as int : null,
      comparisonMetrics: [
        if (json['comparisonMetrics'] case final List rows)
          for (final row in rows.whereType<Map>())
            if (row['source'] case final String id)
              if (WidgetMeasure.values
                      .where((m) => m.name == row['measure'])
                      .firstOrNull
                  case final WidgetMeasure measure)
                (sourceId: id, measure: measure),
      ],
      percentChange: json['percentChange'] == true,
      runningTotal: json['runningTotal'] == true,
    );
  }
}

class AnalyticsSnapshot {
  const AnalyticsSnapshot({
    required this.range,
    required this.asOf,
    required this.unit,
    required this.value,
    required this.points,
    this.goal,
    this.previous,
    this.previousRange,
    this.comparedRange,
    this.series = const [],
    this.limitSeriesIndex,
    this.movingSeriesIndex,
    this.comparisonRows = const [],
  });

  final DateSpan range;
  final DateTime asOf;
  final String unit;
  final double? value, goal, previous;
  final DateSpan? previousRange, comparedRange;
  final List<({DateSpan range, double? value})> points;
  final List<SnapshotSeries> series;
  final int? limitSeriesIndex, movingSeriesIndex;
  final List<SnapshotComparison> comparisonRows;

  Map<String, Object?> toJson() => {
    'version': 1,
    'range': _rangeJson(range),
    'asOf': asOf.toIso8601String(),
    'unit': unit,
    'value': value,
    'goal': goal,
    'previous': previous,
    'previousRange': previousRange == null ? null : _rangeJson(previousRange!),
    'comparedRange': comparedRange == null ? null : _rangeJson(comparedRange!),
    'noData':
        value == null &&
        series.every((row) => row.values.every((value) => value == null)) &&
        comparisonRows.every(
          (row) => row.current == null && row.previous == null,
        ),
    'series': [
      for (final row in series) {'label': row.label, 'values': row.values},
    ],
    'comparisonRows': [
      for (final row in comparisonRows)
        {
          'label': row.label,
          'unit': row.unit,
          'current': row.current,
          'previous': row.previous,
        },
    ],
    'points': [
      for (final point in points)
        {..._rangeJson(point.range), 'value': point.value},
    ],
  };

  static Map<String, Object?> _rangeJson(DateSpan span) => {
    'start': span.start.toIso8601String(),
    'end': span.end.toIso8601String(),
  };
}

final _snapshots =
    Expando<Map<(String, DateSpan, StatsPeriod, int?), AnalyticsSnapshot>>();

AnalyticsSnapshot widgetSnapshot(
  AnalyticsWidgetDefinition definition,
  WidgetSource source,
  Statistics stats,
  DateSpan range,
  StatsPeriod effectivePeriod, {
  int? pointBudget,
}) {
  final cache = _snapshots[stats] ??= {};
  final key = (
    jsonEncode(definition.toJson()),
    range,
    effectivePeriod,
    pointBudget,
  );
  if (cache[key] case final cached?) return cached;
  if (cache.length >= 128) cache.remove(cache.keys.first);
  return cache[key] = _calculateSnapshot(
    definition,
    source,
    stats,
    range,
    effectivePeriod,
    pointBudget,
  );
}

AnalyticsSnapshot _calculateSnapshot(
  AnalyticsWidgetDefinition definition,
  WidgetSource source,
  Statistics stats,
  DateSpan range,
  StatsPeriod effectivePeriod,
  int? pointBudget,
) {
  final view = definition.view;
  final measure = definition.measure;
  if (!source.views.contains(view) && view != WidgetView.goal) {
    return AnalyticsSnapshot(
      range: stats.elapsed(range),
      asOf: stats.asOf,
      unit: '',
      value: null,
      points: [],
    );
  }
  final elapsed = stats.elapsed(range);
  final comparison =
      (view == WidgetView.comparison ||
          definition.metricComparison && !measure.streak)
      ? effectivePeriod.comparison(range, stats.today, equalDays: true)
      : null;
  final current = comparison?.current ?? elapsed;
  final runningTotal =
      view == WidgetView.line && source.additive && definition.runningTotal;
  final groups = view.trend
      ? widgetBuckets(elapsed, definition.grouping, pointBudget: pointBudget)
      : <DateSpan>[];
  final effectiveGrouping = effectiveWidgetGrouping(
    elapsed,
    definition.grouping,
    pointBudget: pointBudget,
  );
  List<double?> values(WidgetSource item) {
    var running = 0.0;
    return [
      for (final group in groups)
        switch (item.value(
          stats,
          group,
          runningTotal
              ? WidgetMeasure.total
              : effectiveGrouping == WidgetGrouping.day && item.tracker != null
              ? WidgetMeasure.latest
              : item.measures(view).contains(measure)
              ? measure
              : item.measures(view).first,
        )) {
          final double n when runningTotal => running += n,
          final n => n,
        },
    ];
  }

  final primary = values(source);
  final compatible = stats.facts.trackers.trackers
      .where(
        (tracker) =>
            tracker.id == definition.compareTrackerId &&
            source.compatibleSeries(tracker),
      )
      .firstOrNull;
  final tracker = source.tracker;
  final moving = definition.rolling;
  final hasLimitLine =
      tracker?.kind.threshold == true &&
      definition.showLimit &&
      !runningTotal &&
      limitLineCompatible(view, measure, effectiveGrouping);
  final hasMovingLine =
      view == WidgetView.line &&
      !runningTotal &&
      moving != null &&
      tracker != null &&
      measure.rawEquivalent &&
      (effectiveGrouping == WidgetGrouping.day ||
          measure == WidgetMeasure.average) &&
      tracker.kind != TrackerKind.time;
  final series = <SnapshotSeries>[
    if (view.trend) (label: source.title, values: primary),
    if (view.trend && compatible != null)
      (
        label: compatible.title,
        values: values(WidgetSource.tracker(compatible)),
      ),
    if (hasLimitLine)
      (
        label: effectiveGrouping == WidgetGrouping.day
            ? tracker!.kind.label
            : 'Average daily ${tracker!.kind.label.toLowerCase()}',
        values: [
          for (final group in groups)
            _historicalLimit(stats, tracker, group, effectiveGrouping),
        ],
      ),
    if (hasMovingLine)
      (
        label: '$moving-day average',
        values: _rollingBuckets(
          stats.rolling(tracker, elapsed, moving),
          groups,
        ),
      ),
  ];
  double? previous(WidgetSource item, WidgetMeasure measure) =>
      comparison == null || comparison.previous.end.isBefore(stats.first)
      ? null
      : item.value(stats, comparison.previous, measure);
  final value = calendarDays(current) == 0
      ? null
      : source.value(stats, current, measure);
  final prior = previous(source, measure);
  final rows = <SnapshotComparison>[
    if (view == WidgetView.comparison) ...[
      (
        label: source.general == null
            ? '${source.title} · ${source.measureLabel(measure)}'
            : source.title,
        unit: source.unit(measure),
        current: value,
        previous: prior,
      ),
      for (final metric in definition.comparisonMetrics)
        if (resolveWidgetSource(stats, metric.sourceId) case final item?
            when item.views.contains(WidgetView.comparison) &&
                item.measures(WidgetView.comparison).contains(metric.measure))
          (
            label: '${item.title} · ${item.measureLabel(metric.measure)}',
            unit: item.unit(metric.measure),
            current: item.value(stats, current, metric.measure),
            previous: previous(item, metric.measure),
          )
        else
          (
            label: 'Source unavailable',
            unit: '',
            current: null,
            previous: null,
          ),
    ],
  ];
  return AnalyticsSnapshot(
    range: view == WidgetView.goal ? range : elapsed,
    asOf: stats.asOf,
    unit: source.unit(
      runningTotal
          ? WidgetMeasure.total
          : view.trend &&
                source.tracker != null &&
                effectiveGrouping == WidgetGrouping.day
          ? WidgetMeasure.latest
          : measure,
    ),
    value: value,
    goal: definition.goal,
    previous: prior,
    previousRange: comparison?.previous,
    comparedRange:
        comparison?.current ?? (view == WidgetView.comparison ? current : null),
    points: [
      for (final (index, group) in groups.indexed)
        (range: group, value: primary[index]),
    ],
    series: series,
    limitSeriesIndex: hasLimitLine ? (compatible == null ? 1 : 2) : null,
    movingSeriesIndex: hasMovingLine ? series.length - 1 : null,
    comparisonRows: rows,
  );
}

List<double?> _rollingBuckets(List<PointValue> points, List<DateSpan> groups) {
  var index = 0;
  return [
    for (final group in groups)
      (() {
        var sum = 0.0, count = 0;
        while (index < points.length && !points[index].day.isAfter(group.end)) {
          sum += points[index++].value!;
          count++;
        }
        return count == 0 ? null : sum / count;
      })(),
  ];
}

List<WidgetGrouping> groupingChoices(DateSpan range) {
  final days = calendarDays(range);
  final months =
      (range.end.year - range.start.year) * 12 +
      range.end.month -
      range.start.month +
      1;
  return [
    WidgetGrouping.auto,
    if (days > 1 && days <= 120) WidgetGrouping.day,
    if (days > 1 && days <= 120 * 7) WidgetGrouping.week,
    if (months > 1 && months <= 120) WidgetGrouping.month,
    if (range.end.year > range.start.year) WidgetGrouping.year,
  ];
}

bool limitLineCompatible(
  WidgetView view,
  WidgetMeasure measure,
  WidgetGrouping group,
) =>
    view == WidgetView.line &&
    (group == WidgetGrouping.day
        ? measure.rawEquivalent
        : measure == WidgetMeasure.average);

double? _historicalLimit(
  Statistics stats,
  Tracker tracker,
  DateSpan span,
  WidgetGrouping group,
) {
  final facts = stats.facts.trackers;
  if (group == WidgetGrouping.day) {
    return tracker.covers(span.start)
        ? facts.goal(tracker, span.start)?.limit?.toDouble()
        : null;
  }
  final observations = stats.tracker(tracker, span).numbers;
  if (observations.isEmpty) return null;
  var sum = 0.0;
  for (final entry in observations) {
    final limit = facts.goal(tracker, entry.day)?.limit;
    if (limit == null) return null;
    sum += limit;
  }
  return sum / observations.length;
}

WidgetGrouping effectiveWidgetGrouping(
  DateSpan range,
  WidgetGrouping requested, {
  int? pointBudget,
  bool weekly = false,
}) {
  final days = calendarDays(range);
  final auto = !weekly && days <= (pointBudget ?? 45)
      ? WidgetGrouping.day
      : days <= (pointBudget == null ? 308 : pointBudget * 7 - 6)
      ? WidgetGrouping.week
      : days <= (pointBudget == null ? 1350 : pointBudget * 28)
      ? WidgetGrouping.month
      : WidgetGrouping.year;
  return requested != WidgetGrouping.auto &&
          (!weekly || requested != WidgetGrouping.day) &&
          groupingChoices(range).contains(requested)
      ? requested
      : auto;
}

List<DateSpan> widgetBuckets(
  DateSpan range,
  WidgetGrouping requested, {
  int? pointBudget,
  bool weekly = false,
}) {
  final group = effectiveWidgetGrouping(
    range,
    requested,
    pointBudget: pointBudget,
  );
  final period = StatsPeriod.values.byName(group.name);
  return [
    for (
      var start = range.start;
      !start.isAfter(range.end);
      start = _nextBucket(period, start)
    )
      (
        start: start,
        end: earlier(range.end, localDay(_nextBucket(period, start), -1)),
      ),
  ];
}

DateTime _nextBucket(StatsPeriod period, DateTime date) => switch (period) {
  StatsPeriod.week => localDay(date, 8 - date.weekday),
  StatsPeriod.month => DateTime(date.year, date.month + 1),
  StatsPeriod.year => DateTime(date.year + 1),
  _ => localDay(date, 1),
};

extension WidgetViewLayout on WidgetView {
  CardFamily get layoutFamily => switch (this) {
    WidgetView.metric => CardFamily.metric,
    WidgetView.line ||
    WidgetView.bar ||
    WidgetView.distribution => CardFamily.chart,
    WidgetView.goal => CardFamily.goal,
    WidgetView.board || WidgetView.comparison => CardFamily.solo,
  };
}
