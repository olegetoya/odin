import 'dart:convert';
import 'dart:math' as math;

import '../../core/record_id.dart';
import '../../core/day.dart' show localDay;
import '../trackers/tracker.dart';
import '../trackers/habit_progress.dart';
import 'statistics.dart';

enum WidgetView {
  metric('Single value'),
  line('Line chart'),
  bar('Bar chart'),
  cumulative('Running total'),
  distribution('Distribution'),
  comparison('Period comparison'),
  goal('Goal progress'),
  history('History table'),
  journal('Journal'),
  board('Activity Board'),
  heatmap('Calendar heatmap');

  const WidgetView(this.label);
  final String label;
  bool get trend => this == line || this == bar || this == cumulative;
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

enum ComputedOperation {
  sum('Sum'),
  difference('Difference'),
  mean('Average');

  const ComputedOperation(this.label);
  final String label;
}

class ComputedSource {
  ComputedSource({
    String? id,
    required this.title,
    required this.leftId,
    required this.rightId,
    required this.operation,
  }) : id = id ?? newRecordId();

  final String id, title, leftId, rightId;
  final ComputedOperation operation;
  String get sourceId => 'computed:$id';

  static bool operandAllowed(Tracker item) => [
    TrackerKind.duration,
    TrackerKind.counter,
    TrackerKind.limit,
  ].contains(item.kind);

  static (String, double) _unit(TrackerUnit unit) => switch (unit) {
    TrackerUnit.milligrams => ('mass', .001),
    TrackerUnit.grams => ('mass', 1),
    TrackerUnit.kilograms => ('mass', 1000),
    TrackerUnit.milliliters => ('volume', 1),
    TrackerUnit.liters => ('volume', 1000),
    _ => (unit.name, 1),
  };

  static bool compatible(Tracker a, Tracker b) =>
      a.id != b.id &&
      a.kind == b.kind &&
      operandAllowed(a) &&
      _unit(a.unit).$1 == _unit(b.unit).$1;

  (Tracker, Tracker)? operands(Statistics stats) {
    final trackers = stats.facts.trackers.trackers;
    final left = trackers.where((item) => item.id == leftId).firstOrNull;
    final right = trackers.where((item) => item.id == rightId).firstOrNull;
    return left != null && right != null && compatible(left, right)
        ? (left, right)
        : null;
  }

  List<PointValue> series(Statistics stats, DateSpan range) {
    final pair = operands(stats);
    if (pair == null) return [];
    final (left, right) = pair;
    final factor = _unit(right.unit).$2 / _unit(left.unit).$2;
    final rightValues = {
      for (final item in stats.tracker(right, range).numbers)
        item.day: item.value * factor,
    };
    return [
      for (final item in stats.tracker(left, range).numbers)
        if (rightValues[item.day] case final double other)
          (
            day: item.day,
            value: switch (operation) {
              ComputedOperation.sum => item.value + other,
              ComputedOperation.difference => item.value - other,
              ComputedOperation.mean => (item.value + other) / 2,
            },
          ),
    ];
  }

  Map<String, Object> toJson() => {
    'version': 1,
    'id': id,
    'title': title,
    'left': leftId,
    'right': rightId,
    'operation': operation.name,
  };

  static ComputedSource? parse(Object? raw) {
    if (raw is! Map || raw['version'] != 1) return null;
    final id = raw['id'],
        title = raw['title'],
        left = raw['left'],
        right = raw['right'];
    final op = ComputedOperation.values
        .where((op) => op.name == raw['operation'])
        .firstOrNull;
    if (id is! String ||
        title is! String ||
        left is! String ||
        right is! String ||
        left == right ||
        op == null) {
      return null;
    }
    return ComputedSource(
      id: id,
      title: title,
      leftId: left,
      rightId: right,
      operation: op,
    );
  }
}

class WidgetSource {
  const WidgetSource.general(GeneralSource source)
    : general = source,
      tracker = null,
      computed = null,
      computedUnit = null;
  const WidgetSource.tracker(Tracker source)
    : tracker = source,
      general = null,
      computed = null,
      computedUnit = null;
  const WidgetSource.fromComputed(this.computed, this.computedUnit)
    : general = null,
      tracker = null;

  final GeneralSource? general;
  final Tracker? tracker;
  final ComputedSource? computed;
  final TrackerUnit? computedUnit;
  String get id =>
      general?.id ?? computed?.sourceId ?? 'tracker:${tracker!.id}';
  String get title => general?.label ?? computed?.title ?? tracker!.title;

  List<WidgetView> get views {
    if (computed != null) {
      return [
        WidgetView.metric,
        WidgetView.line,
        WidgetView.bar,
        WidgetView.cumulative,
        WidgetView.comparison,
        WidgetView.goal,
      ];
    }
    final kind = tracker?.kind;
    return [
      WidgetView.metric,
      if (general == GeneralSource.tasks ||
          general == GeneralSource.taskRate ||
          general == GeneralSource.perfect ||
          kind != null && kind != TrackerKind.time) ...[
        WidgetView.board,
        WidgetView.heatmap,
      ],
      if (general == GeneralSource.tasks ||
          general == GeneralSource.taskRate ||
          kind != null && kind != TrackerKind.text) ...[
        WidgetView.line,
        WidgetView.bar,
        if (additive) WidgetView.cumulative,
      ],
      if (kind != null &&
          !kind.checkable &&
          kind != TrackerKind.text &&
          kind != TrackerKind.time)
        WidgetView.distribution,
      if (kind != TrackerKind.time) WidgetView.comparison,
      if (general == GeneralSource.tasks ||
          general == GeneralSource.perfect ||
          kind != null &&
              !kind.checkable &&
              kind != TrackerKind.time &&
              kind != TrackerKind.text)
        WidgetView.goal,
      if (kind != null)
        kind == TrackerKind.text ? WidgetView.journal : WidgetView.history,
    ];
  }

  bool get additive => switch (tracker?.kind) {
    TrackerKind.counter || TrackerKind.duration || TrackerKind.limit => true,
    null => general == GeneralSource.tasks,
    _ => false,
  };

  List<WidgetMeasure> measures(WidgetView view) {
    if (view == WidgetView.cumulative) {
      return [WidgetMeasure.total];
    }
    if (computed != null) {
      return [
        WidgetMeasure.total,
        WidgetMeasure.average,
        WidgetMeasure.minimum,
        WidgetMeasure.maximum,
        WidgetMeasure.latest,
        if (view != WidgetView.goal) WidgetMeasure.count,
      ];
    }
    final kind = tracker?.kind;
    if (kind == TrackerKind.weekly && view.trend) {
      return [WidgetMeasure.positive];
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
      TrackerKind.text => [WidgetMeasure.count],
      TrackerKind.time => [
        WidgetMeasure.latest,
        WidgetMeasure.average,
        if (!view.trend) WidgetMeasure.count,
      ],
      TrackerKind.daily || TrackerKind.weekly => [
        WidgetMeasure.rate,
        WidgetMeasure.positive,
        if (kind == TrackerKind.weekly) WidgetMeasure.individualCompletions,
        WidgetMeasure.count,
        if (!view.trend && kind.habit) ...[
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
        if (view != WidgetView.goal) WidgetMeasure.count,
        if (kind == TrackerKind.limit) ...[
          if (view != WidgetView.goal) WidgetMeasure.limitRate,
          if (view == WidgetView.metric) WidgetMeasure.currentStreak,
          WidgetMeasure.violations,
        ],
      ],
    };
  }

  String measureLabel(WidgetMeasure measure) =>
      tracker?.kind == TrackerKind.weekly && measure == WidgetMeasure.positive
      ? 'Weekly goals met'
      : measure.label;

  bool compatibleSeries(Tracker other) {
    final item = tracker;
    return item != null &&
        item.id != other.id &&
        item.kind == other.kind &&
        item.unit == other.unit &&
        !item.kind.checkable &&
        item.kind != TrackerKind.text;
  }

  bool isDuration(WidgetMeasure measure) =>
      unit(measure) == TrackerUnit.minutes.label &&
      (tracker?.kind == TrackerKind.duration || computed != null);

  bool supportsPace(WidgetMeasure measure) =>
      measure == WidgetMeasure.total &&
      (additive ||
          general == GeneralSource.perfect ||
          computed?.operation == ComputedOperation.sum);

  String unit(WidgetMeasure measure) {
    if (measure.percentage) return '%';
    if (measure == WidgetMeasure.count) return 'records';
    if (measure == WidgetMeasure.violations) return 'violations';
    if (computedUnit != null) return computedUnit!.label;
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

  double? value(Statistics stats, DateSpan span, WidgetMeasure measure) {
    if (computed case final source?) {
      final values = source
          .series(stats, span)
          .map((item) => item.value!)
          .toList();
      if (values.isEmpty) return null;
      final sum = values.fold(0.0, (a, b) => a + b);
      return switch (measure) {
        WidgetMeasure.total => sum,
        WidgetMeasure.average => sum / values.length,
        WidgetMeasure.minimum => values.reduce(math.min),
        WidgetMeasure.maximum => values.reduce(math.max),
        WidgetMeasure.latest => values.last,
        WidgetMeasure.count => values.length.toDouble(),
        _ => null,
      };
    }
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
      if (item.kind == TrackerKind.limit) {
        if (!item.covers(anchor)) return null;
        final facts = stats.facts.trackers;
        final history = stats.tracker(item, (start: item.start, end: anchor));
        if (!history.numbers.any(
          (entry) => facts.goal(item, entry.day)?.limit != null,
        )) {
          return null;
        }
        var day = anchor;
        if (day == stats.today && facts.entry(item, day)?.value == null) {
          day = localDay(day, -1);
        }
        var streak = 0;
        while (item.covers(day)) {
          final value = facts.entry(item, day)?.value;
          final limit = facts.goal(item, day)?.limit;
          if (value is! num || limit == null || value > limit) break;
          streak++;
          day = localDay(day, -1);
        }
        return streak.toDouble();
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
        return data.progress?.best.toDouble();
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
        var evaluated = 0, exceeded = 0;
        for (final entry in data.numbers) {
          final limit = stats.facts.trackers.goal(item, entry.day)?.limit;
          if (limit == null) continue;
          evaluated++;
          if (entry.value > limit) exceeded++;
        }
        if (evaluated == 0) return null;
        return measure == WidgetMeasure.violations
            ? exceeded.toDouble()
            : _percent(fraction(evaluated - exceeded, evaluated));
    }
  }

  static double? _percent(double? rate) => rate == null ? null : rate * 100;
}

WidgetSource? resolveWidgetSource(
  Statistics stats,
  String id, [
  List<ComputedSource> computed = const [],
]) {
  for (final item in computed) {
    if (item.operands(stats) case (final left, _) when item.sourceId == id) {
      return WidgetSource.fromComputed(item, left.unit);
    }
  }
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
    this.showPace = false,
    this.metricComparison = false,
    this.bins,
    this.comparisonMetrics = const [],
    this.percentChange = false,
    this.historyRows = 5,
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
  final bool upperLimit, showLimit, ring, metricComparison, showPace;
  final String? compareTrackerId;
  final int? bins;
  final List<ComparisonMetric> comparisonMetrics;
  final bool percentChange;
  final int historyRows;

  String displayTitle(WidgetSource? source) {
    if (title.isNotEmpty) return title;
    if (source == null) return 'Source unavailable';
    if (view == WidgetView.goal) return '${source.title} goal';
    if (source.general != null) return source.title;
    final label = switch (view) {
      WidgetView.history ||
      WidgetView.journal ||
      WidgetView.distribution ||
      WidgetView.board ||
      WidgetView.heatmap => view.label,
      _ => measure.label,
    };
    return '${source.title} · $label';
  }

  AnalyticsWidgetDefinition duplicate() =>
      parse({...toJson(), 'id': newRecordId(), 'galleryPreset': null})!;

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
    if (showPace) 'showPace': true,
    'metricComparison': metricComparison,
    'bins': bins,
    'comparisonMetrics': [
      for (final item in comparisonMetrics)
        {'source': item.sourceId, 'measure': item.measure.name},
    ],
    'percentChange': percentChange,
    'historyRows': historyRows,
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
      showPace: json['showPace'] == true,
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
      historyRows: [3, 5, 10].contains(json['historyRows'])
          ? json['historyRows'] as int
          : 5,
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
    this.comparisonRows = const [],
  });

  final DateSpan range;
  final DateTime asOf;
  final String unit;
  final double? value, goal, previous;
  final DateSpan? previousRange, comparedRange;
  final List<({DateSpan range, double? value})> points;
  final List<SnapshotSeries> series;
  final int? limitSeriesIndex;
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
  List<ComputedSource> computed = const [],
  int? pointBudget,
}) {
  final cache = _snapshots[stats] ??= {};
  final key = (
    jsonEncode([
      definition.toJson(),
      for (final item in computed) item.toJson(),
    ]),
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
    computed,
    pointBudget,
  );
}

AnalyticsSnapshot _calculateSnapshot(
  AnalyticsWidgetDefinition definition,
  WidgetSource source,
  Statistics stats,
  DateSpan range,
  StatsPeriod effectivePeriod,
  List<ComputedSource> computed,
  int? pointBudget,
) {
  final view = definition.view;
  final measure = definition.measure;
  final elapsed = stats.elapsed(range);
  final comparison =
      (view == WidgetView.comparison ||
          definition.metricComparison && !measure.streak)
      ? effectivePeriod.comparison(range, stats.today, equalDays: true)
      : null;
  final current = comparison?.current ?? elapsed;
  final weekly = view.trend && source.tracker?.kind == TrackerKind.weekly;
  final groups = view.trend
      ? widgetBuckets(
          elapsed,
          definition.grouping,
          pointBudget: pointBudget,
          weekly: weekly,
        )
      : <DateSpan>[];
  final effectiveGrouping = effectiveWidgetGrouping(
    elapsed,
    definition.grouping,
    pointBudget: pointBudget,
    weekly: weekly,
  );
  final weeklySeries = <SnapshotSeries>[];
  if (weekly && groups.isNotEmpty) {
    final weeks = stats.tracker(source.tracker!, elapsed).weeks;
    final counts = List<double?>.filled(groups.length, null);
    final targets = List<double?>.filled(groups.length, null);
    var index = 0;
    for (final week in weeks) {
      final date = later(elapsed.start, week.monday);
      while (index + 1 < groups.length && date.isAfter(groups[index].end)) {
        index++;
      }
      counts[index] = (counts[index] ?? 0) + week.count;
      targets[index] = (targets[index] ?? 0) + week.target;
    }
    weeklySeries.addAll([
      (label: 'Completed', values: counts),
      (label: 'Goal', values: targets),
    ]);
  }
  List<double?> values(WidgetSource item) {
    var running = 0.0;
    return [
      for (final group in groups)
        switch (item.value(stats, group, measure)) {
          final double n when view == WidgetView.cumulative => running += n,
          final n => n,
        },
    ];
  }

  final primary = weeklySeries.firstOrNull?.values ?? values(source);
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
      tracker?.kind == TrackerKind.limit &&
      definition.showLimit &&
      limitLineCompatible(view, measure, effectiveGrouping);
  final series = <SnapshotSeries>[
    if (weekly)
      ...weeklySeries
    else if (view.trend)
      (label: source.title, values: primary),
    if (view.trend && compatible != null)
      (
        label: compatible.title,
        values: values(WidgetSource.tracker(compatible)),
      ),
    if (hasLimitLine)
      (
        label: effectiveGrouping == WidgetGrouping.day
            ? 'Limit'
            : 'Average daily limit',
        values: [
          for (final group in groups)
            _historicalLimit(stats, tracker!, group, effectiveGrouping),
        ],
      ),
    if (view == WidgetView.line &&
        moving != null &&
        tracker != null &&
        measure.rawEquivalent &&
        (effectiveGrouping == WidgetGrouping.day ||
            measure == WidgetMeasure.average) &&
        tracker.kind != TrackerKind.time)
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
        if (resolveWidgetSource(stats, metric.sourceId, computed)
            case final item?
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
    unit: weekly ? 'Weekly completions' : source.unit(measure),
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
    comparisonRows: rows,
  );
}

typedef GoalPace = ({double expected, double current, double? required});

GoalPace? goalPace({
  required DateSpan range,
  required DateTime today,
  required double? actual,
  required double target,
}) {
  if (actual == null ||
      actual < 0 ||
      target <= 0 ||
      !actual.isFinite ||
      !target.isFinite ||
      today.isBefore(range.start)) {
    return null;
  }
  final totalDays = calendarDays(range);
  final elapsed = calendarDays((
    start: range.start,
    end: earlier(today, range.end),
  ));
  if (elapsed == 0) return null;
  final remaining = totalDays - elapsed;
  return (
    expected: target * (elapsed / totalDays),
    current: actual / elapsed,
    required: remaining > 0 ? math.max(0.0, target - actual) / remaining : null,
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
    weekly: weekly,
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
