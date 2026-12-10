import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/layout.dart';
import 'package:odin/app/obsidian.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/day.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/insights/analytics_config.dart';
import 'package:odin/features/insights/analytics_panels.dart';
import 'package:odin/features/insights/analytics_widget.dart';
import 'package:odin/features/insights/analytics_widget_card.dart';
import 'package:odin/features/insights/analytics_widget_editor.dart';
import 'package:odin/features/insights/insights.dart';
import 'package:odin/features/insights/charts.dart';
import 'package:odin/features/insights/pin_editor.dart';
import 'package:odin/features/insights/statistics.dart';
import 'package:odin/features/insights/widget_heatmap.dart';
import 'package:odin/features/insights/widget_presets.dart';
import 'package:odin/features/reviews/review_repository.dart';
import 'package:odin/features/reviews/review_workspace.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/today/dashboard_layout.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

final monday = DateTime(2026, 12, 7);
DateTime day(int offset) => localDay(monday, offset);
DateSpan dates(int start, int end) => (start: day(start), end: day(end));

TrackerDraft draft(TrackerKind kind, {int target = 1, String? title}) =>
    TrackerDraft(
      title: title ?? kind.label,
      kind: kind,
      icon: TrackerIcon.check,
      unit: kind.units.first,
      start: monday,
      target: target,
      limit: kind == TrackerKind.limit ? 10 : null,
    );

void main() {
  test(
    'Weighted task completion excludes future plans and re-reads edited facts',
    () async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final tasks = TaskRepository(db);
      final reviews = ReviewRepository(db, clock: () => day(2));
      final trackers = TrackerRepository(db);
      final workspace = ReviewWorkspace(tasks, trackers, reviews);
      await tasks.add(day(0), [
        const TaskDraft('A'),
        const TaskDraft('B'),
        const TaskDraft('C'),
      ]);
      await tasks.add(day(1), [const TaskDraft('D')]);
      await tasks.add(day(5), [const TaskDraft('Future')]);
      final items = (await tasks.read()).on(monday);
      await tasks.complete(items[0], true);
      await tasks.complete((await tasks.read()).on(day(1)).single, true);
      await db.customStatement('UPDATE tasks SET moved_to = ? WHERE id = ?', [
        '2026-12-12',
        items[1].id,
      ]);
      final initial = Statistics(await workspace.read(), day(2));
      final result = initial.totals(dates(0, 6));
      expect(result.tasks, (planned: 4, completed: 2));
      expect(result.completion, .5);
      expect(result.perfect, 1);
      expect(result.expectedReports, 0);
      expect(result.days, 3);
      expect(initial.totals(dates(4, 6)).completion, isNull);
      expect(initial.totals(dates(-3, -1)).completion, isNull);
      await tasks.complete(
        (await tasks.read())
            .on(monday)
            .firstWhere((task) => task.id == items[2].id),
        true,
      );
      final revised = Statistics(await workspace.read(), day(2));
      expect(revised.totals(dates(0, 6)).completion, .75);
      expect(initial.totals(dates(0, 6)).completion, .5);
    },
  );

  test('Tracker coverage respects rest, freeze, archive, historical goal versions and explicit zero', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var clock = monday;
    final repo = TrackerRepository(db, clock: () => clock);
    final workspace = ReviewWorkspace(
      TaskRepository(db),
      repo,
      ReviewRepository(db),
    );
    for (final kind in [
      TrackerKind.counter,
      TrackerKind.daily,
      TrackerKind.weekly,
      TrackerKind.numeric,
    ]) {
      await repo.create(draft(kind));
    }
    final [counter, daily, weekly, numeric] = (await repo.read()).trackers;
    await repo.setValue(counter.id, day(0), 1);
    await repo.setValue(weekly.id, day(0), true);
    await repo.setValue(daily.id, day(0), true);
    await repo.setValue(numeric.id, day(0), 0);
    await repo.edit(weekly.id, draft(TrackerKind.weekly, target: 3));
    await db.customStatement(
      "INSERT INTO legacy_habit_protection VALUES ('2026-12-08')",
    );
    clock = day(2);
    await repo.setFreeze(true, reason: '休息');
    await repo.archive(counter.id);
    clock = day(3);
    await repo.setFreeze(false);
    clock = day(14);
    await repo.setValue(weekly.id, day(7), true);
    await repo.setValue(weekly.id, day(8), true);
    await repo.setValue(weekly.id, day(9), true);
    final stats = Statistics(await workspace.read(), clock);
    final archived = stats.facts.trackers.trackers.singleWhere(
      (t) => t.id == counter.id,
    );
    final counterStats = stats.tracker(archived, dates(0, 10));
    expect(
      (counterStats.sum, counterStats.eligible, counterStats.entries.length),
      (1, 3, 1),
    );
    expect(stats.tracker(daily, dates(0, 3)).eligible, 2);
    expect(stats.tracker(numeric, dates(0, 3)).numbers.single.value, 0);
    expect(stats.tracker(numeric, dates(1, 3)).average, isNull);
    final weeks = stats.tracker(weekly, dates(0, 13)).weeks;
    expect(weeks.map((w) => (w.count, w.target, w.frozen, w.eligible)), [
      (1, 1, false, true),
      (3, 3, false, true),
    ]);
    expect(stats.totals(dates(0, 13)).weeklyMet, 2);
  });

  test('Limit buckets evaluate real values and the historical limit on matching dates', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var clock = day(0);
    final repo = TrackerRepository(db, clock: () => clock);
    final workspace = ReviewWorkspace(
      TaskRepository(db),
      repo,
      ReviewRepository(db),
    );
    TrackerDraft limit(int cap) => TrackerDraft(
      title: 'Limit',
      kind: TrackerKind.limit,
      icon: TrackerIcon.check,
      unit: TrackerUnit.count,
      start: monday,
      limit: cap,
    );
    await repo.create(limit(5));
    final tracker = (await repo.read()).trackers.single;
    clock = day(3);
    await repo.edit(tracker.id, limit(4));
    await db.customStatement(
      'UPDATE tracker_goal_versions SET effective_day = ? WHERE tracker_id = ? AND limit_value = 4',
      [dayKey(day(3)), tracker.id],
    );
    clock = day(8);
    for (final (offset, number) in [3, 5, 7, 2, 4, 6, 1, 0].indexed) {
      await repo.setValue(tracker.id, day(offset), number);
    }
    final stats = Statistics(await workspace.read(), clock);
    final source = WidgetSource.tracker(tracker);
    AnalyticsSnapshot chart(WidgetMeasure measure, WidgetGrouping grouping) =>
        widgetSnapshot(
          AnalyticsWidgetDefinition(
            sourceId: source.id,
            view: WidgetView.line,
            measure: measure,
            grouping: grouping,
            showLimit: true,
          ),
          source,
          stats,
          dates(0, 8),
          StatsPeriod.last30,
        );

    final raw = chart(WidgetMeasure.total, WidgetGrouping.day);
    expect(raw.points.map((point) => point.value), [
      3,
      5,
      7,
      2,
      4,
      6,
      1,
      0,
      null,
    ]);
    expect(raw.series.last.values, [5, 5, 5, 4, 4, 4, 4, 4, 4]);
    for (final (measure, expected) in [
      (WidgetMeasure.total, 28),
      (WidgetMeasure.average, 4),
      (WidgetMeasure.minimum, 1),
      (WidgetMeasure.maximum, 7),
      (WidgetMeasure.latest, 1),
    ]) {
      final result = chart(measure, WidgetGrouping.week);
      expect(result.points.map((point) => point.value), [expected, 0]);
      if (measure == WidgetMeasure.average) {
        expect(result.series.last.label, 'Average daily limit');
        expect(result.series.last.values, [31 / 7, 4]);
      } else {
        expect(result.series, hasLength(1));
      }
    }
    expect(source.value(stats, dates(8, 8), WidgetMeasure.currentStreak), 2);
    expect(source.value(stats, dates(8, 8), WidgetMeasure.average), isNull);
    expect(
      source.value(stats, dates(9, 10), WidgetMeasure.currentStreak),
      isNull,
    );
    expect(source.value(stats, dates(0, 8), WidgetMeasure.limitRate), 75);
    await repo.setValue(tracker.id, day(6), 9);
    final edited = Statistics(await workspace.read(), clock);
    expect(source.value(edited, dates(8, 8), WidgetMeasure.currentStreak), 1);
    clock = day(9);
    final missing = Statistics(await workspace.read(), clock);
    expect(source.value(missing, dates(8, 8), WidgetMeasure.currentStreak), 0);
  });

  test(
    'Habit streak extends before the range and a historical miss closes it',
    () async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => day(65));
      final workspace = ReviewWorkspace(
        TaskRepository(db),
        repo,
        ReviewRepository(db),
      );
      await repo.create(draft(TrackerKind.daily));
      final tracker = (await repo.read()).trackers.single;
      for (var offset = 0; offset < 64; offset++) {
        await repo.setValue(tracker.id, day(offset), true);
      }
      final source = WidgetSource.tracker(tracker);
      final facts = await workspace.read();
      expect(
        source.value(
          Statistics(facts, day(64)),
          dates(35, 64),
          WidgetMeasure.currentStreak,
        ),
        64,
      );
      expect(
        source.value(
          Statistics(facts, day(65)),
          dates(35, 64),
          WidgetMeasure.currentStreak,
        ),
        0,
      );
      expect(
        source.value(
          Statistics(facts, day(65)),
          dates(35, 63),
          WidgetMeasure.currentStreak,
        ),
        64,
      );
    },
  );

  test(
    'Comparable dates use calendar boundaries and aligned elapsed samples',
    () {
      final today = DateTime(2026, 3, 30);
      final selected = StatsPeriod.month.span(today, today, today);
      final comparison = StatsPeriod.month.comparison(selected, today)!;
      expect(comparison.current.end, DateTime(2026, 3, 28));
      expect(comparison.previous.end, DateTime(2026, 2, 28));
      expect(StatsPeriod.week.span(day(3), monday, day(3)).start, monday);
      expect(StatsPeriod.custom.comparison(selected, today), isNull);
      expect(StatsPeriod.all.comparison(selected, today), isNull);
      expect(
        calendarDays(comparison.current),
        calendarDays(comparison.previous),
      );
    },
  );

  test('Rolling averages skip missing observations and circular time handles midnight', () {
    final samples = [
      (day: day(0), value: 0.0),
      (day: day(6), value: 6.0),
      (day: day(7), value: 8.0),
    ];
    expect(rollingMean(samples, 7).map((e) => e.value), [0, 3, 7]);
    expect(rollingMean(samples, 30).last.value, closeTo(14 / 3, 1e-10));
    final mean = circularTime([23 * 60 + 50, 10])!;
    expect(mean.round() % 1440, 0);
    expect(circularTime([0, 720]), isNull);
  });

  test('Pinned configuration and a custom Insights layout survive reopening SQLite', () async {
    final dir = await Directory.systemTemp.createTemp('odin-insights-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/test.sqlite');
    final db = OdinDatabase(NativeDatabase(file));
    final config = AnalyticsConfig(db);
    final layout = [(panel: AnalyticsPanel.trend, width: PanelWidth.full)];
    await config.saveLayout(layout);
    await config.addPin(
      ChartPin(
        id: 'chart',
        period: StatsPeriod.custom,
        chart: ChartKind.line,
        trackerId: 'tracker',
        range: dates(0, 2),
        asMetric: true,
      ),
    );
    await db.close();
    final reopened = OdinDatabase(NativeDatabase(file));
    addTearDown(reopened.close);
    final saved = AnalyticsConfig(reopened);
    expect(await saved.layout(), layout);
    final pin = (await saved.pins()).single;
    expect(
      (pin.id, pin.period, pin.chart, pin.trackerId, pin.range, pin.asMetric),
      (
        'chart',
        StatsPeriod.custom,
        ChartKind.line,
        'tracker',
        dates(0, 2),
        true,
      ),
    );
  });

  testWidgets(
    'Task trend shows one completed series and preserves missing dates',
    (tester) async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final tasks = TaskRepository(db);
      final workspace = ReviewWorkspace(
        tasks,
        TrackerRepository(db),
        ReviewRepository(db),
      );
      await tasks.add(day(0), [const TaskDraft('Not completed')]);
      await tasks.add(day(2), [const TaskDraft('Completed')]);
      await tasks.complete((await tasks.read()).on(day(2)).single, true);
      final stats = Statistics(await workspace.read(), day(2));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) =>
                  taskTrend(context, stats, dates(0, 3), ChartKind.bar),
            ),
          ),
        ),
      );
      final chart = tester.widget<DataChart>(find.byType(DataChart));
      expect(chart.series.single.name, 'Completed');
      expect(chart.series.single.values, [0.0, null, 1.0]);
      expect(
        ChartPin.parse({'id': 'old', 'chart': 'weekdays'})?.unavailableChart,
        'weekdays',
      );
    },
  );

  testWidgets(
    'Insights pin flow and layout menu use the same Today workspace',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1080, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final tasks = TaskRepository(db);
      await tasks.add(monday, [const TaskDraft('Recorded task')]);
      await tester.pumpWidget(
        OdinApp(
          today: monday,
          environment: Environment.production,
          tasks: tasks,
          trackers: TrackerRepository(db),
          preferences: const {},
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder find) async {
        await tester.ensureVisible(find);
        await tester.tap(find);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Insights'));
      await tap(find.byTooltip('Customize Insights'));
      await tap(find.text('Reset to default'));
      await tap(find.text('Done'));
      expect(
        (await AnalyticsConfig(db).overview(false)).tiles,
        AnalyticsConfig.overviewDefaults(),
      );

      await tap(find.byTooltip('Completed tasks chart options'));
      await tap(find.text('Pin to Today'));
      await tap(find.widgetWithText(FilledButton, 'Pin to Today'));
      await tap(find.widgetWithText(FilledButton, 'Pin'));
      await tap(find.text('Today').first);
      expect(
        find.descendant(
          of: find.byType(PinnedStatistics),
          matching: find.text('Completed tasks'),
        ),
        findsOneWidget,
      );
      final config = AnalyticsConfig(db);
      final pin = (await config.pins()).single;
      final definition = (await config.definitions()).single;
      expect(pin.definitionId, definition.id);
      expect(pin.period, StatsPeriod.last30);
      expect(definition.view, WidgetView.bar);
      expect(await config.placements(false), isEmpty);
    },
  );

  testWidgets(
    'Overview adapts its metrics, charts and habit limit',
    (tester) async {
      final desktop = OdinLayout.windows;
      await tester.binding.setSurfaceSize(
        desktop ? const Size(1250, 1000) : const Size(390, 844),
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final tasks = TaskRepository(db);
      final trackers = TrackerRepository(db, clock: () => monday);
      final workspace = ReviewWorkspace(tasks, trackers, ReviewRepository(db));
      await tasks.add(monday, [const TaskDraft('Recorded task')]);
      for (var i = 1; i <= 6; i++) {
        await trackers.create(
          TrackerDraft(
            title: 'Habit $i',
            kind: TrackerKind.daily,
            icon: TrackerIcon.check,
            unit: TrackerUnit.unitless,
            start: monday,
          ),
        );
      }
      final facts = await workspace.read();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OdinWorkspace(
                child: InsightsPage(facts, day(2), (_) {}, db),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final first = tester.getRect(
        find.widgetWithText(MetricCard, 'Task completion'),
      );
      final fourth = tester.getRect(
        find.widgetWithText(MetricCard, 'Perfect days'),
      );
      expect(find.widgetWithText(MetricCard, 'Completed tasks'), findsNothing);
      final adherence = tester.getRect(
        find.widgetWithText(MetricCard, 'Habit adherence'),
      );
      expect(adherence.width, closeTo(fourth.width, .01));
      expect(adherence.top, fourth.top);
      if (desktop) {
        expect(first.width, closeTo(fourth.width, .01));
      } else {
        expect(first.width, closeTo(2 * fourth.width + OdinLayout.gap, .01));
      }
      final trend = tester.getRect(
        find
            .ancestor(of: find.byType(DataChart), matching: find.byType(Panel))
            .first,
      );
      final habits = tester.getRect(
        find.widgetWithText(Panel, 'Habit performance'),
      );
      if (desktop) {
        expect(first.top, fourth.top);
        expect(trend.top, habits.top);
        expect(trend.height, habits.height);
        expect(trend.width, closeTo(2 * habits.width, .01));
      } else {
        expect(fourth.top, greaterThan(first.top));
        expect(habits.top, greaterThan(trend.top));
        expect(trend.width, habits.width);
      }
      expect(find.text('Habit ${desktop ? 5 : 3}'), findsOneWidget);
      expect(find.text('Habit ${desktop ? 6 : 4}'), findsNothing);
      final showAll = find.text('Show all');
      await tester.ensureVisible(showAll);
      await tester.tap(showAll);
      await tester.pumpAndSettle();
      expect(find.text('Habit 6'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );

  test('Older layouts retain ordering and compatible widths without duplicate panels', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final config = AnalyticsConfig(db);
    await config.saveOverview(true, [
      (panel: AnalyticsPanel.metrics, width: PanelWidth.full),
      (panel: AnalyticsPanel.trend, width: PanelWidth.wide),
      (panel: AnalyticsPanel.completion, width: PanelWidth.full),
      (panel: AnalyticsPanel.completed, width: PanelWidth.single),
      (panel: AnalyticsPanel.coverage, width: PanelWidth.full),
      (panel: AnalyticsPanel.goals, width: PanelWidth.single),
      (panel: AnalyticsPanel.observations, width: PanelWidth.full),
    ]);
    await config.saveOverviewOrder(true, [
      'panel:metrics',
      'widget:custom-counter',
      'panel:completion',
      'panel:trend',
    ]);
    expect((await config.overview(true)).tiles, [
      (panel: AnalyticsPanel.adherence, width: PanelWidth.single),
      (panel: AnalyticsPanel.perfect, width: PanelWidth.single),
      (panel: AnalyticsPanel.completedTrend, width: PanelWidth.wide),
      (panel: AnalyticsPanel.completion, width: PanelWidth.full),
    ]);
    expect(await config.overviewOrder(true), [
      'panel:adherence',
      'panel:perfect',
      'widget:custom-counter',
      'panel:completion',
      'panel:completedTrend',
    ]);
    await config.saveOverview(false, [
      (panel: AnalyticsPanel.trend, width: PanelWidth.wide),
      (panel: AnalyticsPanel.completedTrend, width: PanelWidth.full),
    ]);
    expect((await config.overview(false)).tiles.single.width, PanelWidth.full);
  });

  test('Overview and Today keep definitions, placements and legacy values independently', () async {
    final dir = await Directory.systemTemp.createTemp('odin-widgets-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/test.sqlite');
    final db = OdinDatabase(NativeDatabase(file));
    final config = AnalyticsConfig(db);
    final legacy = [
      (panel: AnalyticsPanel.observations, width: PanelWidth.full),
    ];
    await config.saveLayout(legacy);
    final oldPin = ChartPin(
      id: 'legacy',
      period: StatsPeriod.custom,
      chart: ChartKind.line,
      trackerId: 'old-tracker',
      range: dates(0, 1),
      hidden: true,
      width: PanelWidth.wide,
    );
    await config.addPin(oldPin);
    final previous = await config.overview(true);
    expect(previous.tiles, isEmpty);
    expect(previous.legacy, isTrue);
    expect((await config.overview(false)).legacy, isTrue);
    await config.saveOverview(true, AnalyticsConfig.overviewDefaults());

    final definition = AnalyticsWidgetDefinition(
      id: 'study',
      sourceId: 'computed:study-combined',
      period: StatsPeriod.custom,
      range: dates(0, 3),
      view: WidgetView.line,
      measure: WidgetMeasure.total,
      title: 'Время учёбы',
    );
    final combined = ComputedSource(
      id: 'study-combined',
      title: 'Study combined',
      leftId: 'first-duration',
      rightId: 'second-duration',
      operation: ComputedOperation.sum,
    );
    await config.addComputedSource(combined);
    final pin = ChartPin(
      id: 'placement',
      definitionId: definition.id,
      platform: 'windows',
      period: StatsPeriod.custom,
      range: dates(0, 1),
      chart: ChartKind.line,
      width: PanelWidth.full,
    );
    await config.saveWidget(definition, placeOnWindows: true, pin: pin);
    final duplicate = definition.duplicate();
    await config.saveWidget(duplicate, placeOnWindows: false);
    await config.savePlacements(true, [
      WidgetPlacement(
        id: definition.id,
        width: PanelWidth.wide,
        hidden: true,
        period: StatsPeriod.custom,
        range: dates(1, 2),
      ),
    ]);
    expect((await config.placements(true)).single.range, dates(1, 2));
    await config.saveOverviewOrder(true, ['widget:study', 'panel:completion']);
    await db.close();

    final reopened = OdinDatabase(NativeDatabase(file));
    addTearDown(reopened.close);
    final saved = AnalyticsConfig(reopened);
    expect(
      (await saved.overview(true)).tiles,
      AnalyticsConfig.overviewDefaults(),
    );
    expect((await saved.overview(false)).tiles, isEmpty);
    expect(await saved.layout(), legacy);
    final storedPlacement = (await saved.placements(true)).single;
    expect(storedPlacement.id, definition.id);
    expect(storedPlacement.range, dates(1, 2));
    expect(storedPlacement.hidden, isTrue);
    expect(storedPlacement.width, PanelWidth.wide);
    expect((await saved.computedSources()).single.toJson(), combined.toJson());
    expect((await saved.definitions()).map((item) => item.toJson()), [
      definition.toJson(),
      duplicate.toJson(),
    ]);
    expect(await saved.overviewOrder(true), [
      'widget:study',
      'panel:completion',
    ]);
    expect(await saved.overviewOrder(false), isEmpty);
    expect((await saved.placements(false)).single.id, duplicate.id);
    expect(
      (await saved.definitions()).map((item) => item.title),
      everyElement(definition.title),
    );
    expect((await saved.pins()).map((pin) => pin.toJson()), [
      oldPin.toJson(),
      pin.toJson(),
    ]);
    await saved.unpinWidget(definition.id, false);
    expect(await saved.pins(), hasLength(2));
    await saved.unpinWidget(definition.id, true);
    expect((await saved.pins()).single.toJson(), oldPin.toJson());
  });

  testWidgets('Comparison settings retain order and replace the old primary', (
    tester,
  ) async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TrackerRepository(db, clock: () => day(5));
    final workspace = ReviewWorkspace(
      TaskRepository(db),
      repo,
      ReviewRepository(db),
    );
    await repo.create(draft(TrackerKind.duration, title: 'Study'));
    await repo.create(draft(TrackerKind.numeric, title: 'Weight'));
    final stats = Statistics(await workspace.read(), day(5));
    final [study, weight] = stats.facts.trackers.trackers
        .map(WidgetSource.tracker)
        .toList();
    final definition = AnalyticsWidgetDefinition(
      id: 'my-comparison',
      sourceId: study.id,
      view: WidgetView.comparison,
      measure: WidgetMeasure.total,
      comparisonMetrics: [
        (sourceId: weight.id, measure: WidgetMeasure.maximum),
      ],
    );
    WidgetEdit? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await editAnalyticsWidget(
                  context,
                  stats,
                  dates(0, 5),
                  StatsPeriod.week,
                  existing: definition,
                );
              },
              child: const Text('Open comparison'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Open comparison'));
    expect(find.text('Display as'), findsNothing);
    expect(find.text('What to track'), findsOneWidget);
    expect(find.text('2 selected'), findsOneWidget);
    await tap(find.byTooltip('Remove Study'));
    expect(find.text('1 selected'), findsOneWidget);
    await tap(find.byTooltip('Remove Weight'));
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Save changes'),
          )
          .onPressed,
      isNull,
    );
    await tap(find.text('What to track'));
    await tester.enterText(find.byType(TextField).last, 'weight');
    await tester.pumpAndSettle();
    await tap(find.widgetWithText(CheckboxListTile, 'Weight'));
    await tester.enterText(find.byType(TextField).last, 'study');
    await tester.pumpAndSettle();
    await tap(find.widgetWithText(CheckboxListTile, 'Study'));
    await tap(find.text('What to track'));
    await tap(find.widgetWithText(FilledButton, 'Save changes'));
    expect(result!.definition.id, definition.id);
    expect(result!.definition.sourceId, weight.id);
    expect(result!.definition.view, WidgetView.comparison);
    expect(result!.definition.comparisonMetrics.single.sourceId, study.id);
  });

  testWidgets('Goal duration and legacy dates round trip through the editor', (
    tester,
  ) async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final trackerRepo = TrackerRepository(db);
    final tasks = TaskRepository(db);
    await trackerRepo.create(draft(TrackerKind.duration));
    final facts = await ReviewWorkspace(
      tasks,
      trackerRepo,
      ReviewRepository(db),
    ).read();
    final source = WidgetSource.tracker(facts.trackers.trackers.single);
    final stats = Statistics(facts, day(3));
    final legacy = AnalyticsWidgetDefinition(
      id: 'legacy-duration',
      sourceId: source.id,
      view: WidgetView.metric,
      measure: WidgetMeasure.total,
      period: StatsPeriod.custom,
      range: dates(0, 2),
    );
    WidgetEdit? result;
    AnalyticsWidgetDefinition? existing = legacy;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await editAnalyticsWidget(
                  context,
                  stats,
                  dates(0, 3),
                  StatsPeriod.last30,
                  sourceId: source.id,
                  existing: existing,
                  initialView: existing == null ? WidgetView.goal : null,
                );
              },
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Fixed dates (legacy)'));
    expect(find.text('Fixed dates (legacy)'), findsOneWidget);
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(result!.definition.toJson(), legacy.toJson());

    existing = null;
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    expect(find.text('Display as'), findsNothing);
    final target = find.widgetWithText(TextField, 'Target (hours)');
    await tester.ensureVisible(target);
    await tester.enterText(target, '0');
    await tester.pumpAndSettle();
    expect(find.text('Enter a positive number.'), findsOneWidget);
    await tester.enterText(target, '3.5');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create goal'));
    await tester.pumpAndSettle();
    final goal = result!.definition;
    expect(goal.goal, 210);
    expect(goal.range!.start, stats.today);
    expect(goal.range!.end, DateTime(2026, 12, 31));
    final snapshot = widgetSnapshot(
      goal,
      source,
      stats,
      goal.range!,
      goal.period!,
    );
    expect(snapshot.range, goal.range);
    expect(snapshot.value, isNull);
    final placement = WidgetPlacement(
      id: goal.id,
      width: PanelWidth.full,
      period: StatsPeriod.custom,
      range: dates(0, 2),
    );
    final pin = ChartPin(period: StatsPeriod.month, chart: ChartKind.line);
    expect(placement.resolve(goal, stats, dates(0, 2)), goal.range);
    expect(pin.resolve(goal, stats), goal.range);
    expect(placement.toJson()['start'], day(0).toIso8601String());
    expect(tester.takeException(), isNull);
  });

  test('Goal pace uses inclusive elapsed calendar dates', () {
    final range = (start: DateTime(2027, 1, 1), end: DateTime(2027, 3, 31));
    final pace = goalPace(
      range: range,
      today: DateTime(2027, 2, 7),
      actual: 124,
      target: 300,
    )!;
    expect(pace.required, closeTo(3.38, .01));
    expect(pace.current, closeTo(3.26, .01));
    expect(
      goalPace(
        range: range,
        today: range.end,
        actual: 124,
        target: 300,
      )!.required,
      isNull,
    );
    expect(
      goalPace(
        range: range,
        today: DateTime(2026, 12, 31),
        actual: 0,
        target: 300,
      ),
      isNull,
    );
    expect(
      goalPace(range: range, today: range.end, actual: null, target: 300),
      isNull,
    );
  });

  testWidgets(
    'Chart pointer exit and new dates clear the tooltip without changing chart geometry',
    (tester) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      for (final kind in [ChartKind.cumulative, ChartKind.histogram]) {
        Future<void> chart(List<String> labels) => tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(20),
                child: DataChart(
                  labels,
                  const [
                    (name: 'Series', values: [2.0, 5.0]),
                  ],
                  kind: kind,
                  compact: true,
                ),
              ),
            ),
          ),
        );
        await chart(['First date', 'Second date']);
        final tooltip = find.byKey(const ValueKey('chart-tooltip'));
        final chartSize = tester.getSize(find.byType(DataChart));
        final origin = tester.getTopLeft(find.byType(DataChart));
        final position = origin + const Offset(120, 35);
        expect(tooltip, findsNothing);
        await mouse.moveTo(origin + const Offset(20, 35));
        await tester.pump();
        expect(tooltip, findsNothing);
        await mouse.moveTo(position);
        await tester.pump();
        expect(tooltip, findsOneWidget);
        await mouse.moveTo(Offset.zero);
        await tester.pump();
        expect(tooltip, findsNothing);
        await tester.tapAt(position);
        await tester.pump();
        expect(tooltip, findsOneWidget);
        expect(tester.getSize(find.byType(DataChart)), chartSize);
        expect(find.text('Series: 2'), findsOneWidget);
        expect(find.byTooltip('Previous point'), findsNothing);
        await chart(['New first date', 'New second date']);
        expect(tooltip, findsNothing);
      }
    },
  );

  testWidgets('Long heatmaps reach the first selected date at phone width', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(340, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final facts = await ReviewWorkspace(
      TaskRepository(db),
      TrackerRepository(db),
      ReviewRepository(db),
    ).read();
    final stats = Statistics(facts, DateTime(2026, 12, 31));
    final range = (start: DateTime(2025, 1, 3), end: DateTime(2026, 12, 31));
    const source = WidgetSource.general(GeneralSource.tasks);
    DateTime? opened;
    Future<void> heatmap({required bool monthly}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: WidgetHeatmap(
                  stats,
                  source,
                  range,
                  monthly: monthly,
                  openDay: (date) => opened = date,
                  key: ValueKey(monthly),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await heatmap(monthly: true);
    expect(
      find.text('Monthly average intensity · Open a month to view its days'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Previous heatmap year'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jan'));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey(DateTime(2025, 1, 1))), findsNothing);
    await tester.tap(find.byKey(ValueKey(range.start)));
    expect(opened, range.start);

    await heatmap(monthly: false);
    final earlier = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'Earlier weeks',
    );
    var pages = 0;
    while (tester.widget<IconButton>(earlier).onPressed != null &&
        pages++ < 53) {
      await tester.tap(earlier);
      await tester.pumpAndSettle();
    }
    expect(pages, greaterThan(1));
    expect(find.byKey(ValueKey(DateTime(2025, 1, 1))), findsNothing);
    await tester.tap(find.byKey(ValueKey(range.start)));
    expect(opened, range.start);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Gallery creates, edits and duplicates a widget and restores it after Reset',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final tasks = TaskRepository(db);
      final trackers = TrackerRepository(db);
      final workspace = ReviewWorkspace(tasks, trackers, ReviewRepository(db));
      await tasks.add(monday, [const TaskDraft('Recorded task')]);
      final facts = await workspace.read();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: InsightsPage(facts, day(2), (_) {}, db),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      expect(find.text('Explore'), findsNothing);
      expect(find.text('Add widget'), findsOneWidget);
      await tap(find.text('Add widget'));
      await tap(find.text('Create widget'));
      expect(find.text('Display as'), findsOneWidget);
      expect(find.text('Single value'), findsOneWidget);
      final title = find.widgetWithText(TextField, 'Widget title (optional)');
      expect(title, findsOneWidget);
      expect(find.text('Advanced settings'), findsNothing);
      await tester.ensureVisible(title);
      await tester.enterText(title, 'My tasks');
      await tap(find.widgetWithText(FilledButton, 'Create widget'));
      await tap(find.byTooltip('Close widget gallery'));
      await tap(find.byTooltip('My tasks options'));
      await tap(find.text('Widget settings'));
      expect(find.text('Display as'), findsNothing);
      expect(find.text('What to track'), findsNothing);
      final settingsTitle = find.widgetWithText(TextField, 'Widget title');
      await tester.ensureVisible(settingsTitle);
      await tester.enterText(settingsTitle, 'Edited task count');
      await tap(find.widgetWithText(FilledButton, 'Save changes'));
      await tap(find.byTooltip('Edited task count options'));
      await tap(find.text('Duplicate'));

      final config = AnalyticsConfig(db);
      expect(await config.definitions(), hasLength(2));
      expect(await config.placements(false), hasLength(2));
      await tap(find.byTooltip('Customize Insights'));
      await tap(find.text('Reset to default'));
      await tap(find.text('Done'));
      expect(await config.placements(false), isEmpty);
      expect(await config.definitions(), hasLength(2));
      await tap(find.text('Add widget'));
      await tap(find.text('My widgets'));
      await tap(find.byTooltip('Add Edited task count').first);
      expect(await config.placements(false), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Gallery search and disclosure preserve tracker order and archive access',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 1350));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => day(5));
      const names = ['Zulu', 'Alpha', 'Echo', 'Delta', 'Bravo'];
      for (final (index, name) in names.indexed) {
        await repo.create(
          draft(
            index == 4 ? TrackerKind.time : TrackerKind.duration,
            title: name,
          ),
        );
      }
      await repo.create(draft(TrackerKind.rating, title: 'Archived rating'));
      await repo.archive((await repo.read()).trackers.last.id);
      final facts = await ReviewWorkspace(
        TaskRepository(db),
        repo,
        ReviewRepository(db),
      ).read();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: InsightsPage(facts, day(5), (_) {}, db),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Add widget'));
      expect(find.text('General'), findsOneWidget);
      expect(find.text('Completed tasks chart'), findsOneWidget);
      expect(find.text('Activity Board'), findsNothing);
      expect(find.text('Key metrics'), findsNothing);
      expect(find.text('Zulu'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Zulu')).dy,
        lessThan(tester.getTopLeft(find.text('Alpha')).dy),
      );
      expect(find.text('Delta'), findsNothing);
      expect(find.text('Show archived trackers'), findsNothing);
      await tap(find.text('Zulu'));
      await tap(find.text('Alpha'));
      expect(find.text('Duration over time'), findsNWidgets(2));
      final search = find.byType(TextField);
      await tester.enterText(search, 'Time over time');
      await tester.pumpAndSettle();
      expect(find.text('Bravo'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Time over time'), findsOneWidget);
      await tester.enterText(search, 'Average rating');
      await tester.pumpAndSettle();
      expect(find.text('Archived rating'), findsOneWidget);
      expect(find.text('Rating · Archived'), findsOneWidget);
      await tester.enterText(search, '');
      await tester.pumpAndSettle();
      expect(find.text('Duration over time'), findsNWidgets(2));
      await tap(find.text('Alpha'));
      await tap(find.text('Zulu'));
      await tap(find.text('More active trackers'));
      expect(find.text('Delta'), findsOneWidget);
      await tap(find.text('Show archived trackers'));
      expect(find.text('Archived trackers'), findsOneWidget);
      await tap(find.text('Hide archived trackers'));
      expect(find.text('Archived rating'), findsNothing);
      await tap(find.text('Show less'));
      expect(find.text('Bravo'), findsNothing);
      await tap(find.text('More templates'));
      expect(find.text('Activity Board'), findsOneWidget);
      expect(find.text('Habit progress'), findsNothing);
      expect(find.text('Reports & more'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'Tracker presets use supported measures and weekly chart keeps targets',
    () async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => day(10));
      for (final kind in TrackerKind.values) {
        await repo.create(draft(kind, target: 3));
      }
      final tracker = (await repo.read()).trackers.firstWhere(
        (item) => item.kind == TrackerKind.weekly,
      );
      await repo.setValue(tracker.id, day(0), true);
      final facts = await ReviewWorkspace(
        TaskRepository(db),
        repo,
        ReviewRepository(db),
      ).read();
      final stats = Statistics(facts, day(10));
      for (final item in facts.trackers.trackers) {
        final source = WidgetSource.tracker(item);
        final choices = trackerPresets(source);
        expect(
          choices,
          hasLength(switch (item.kind) {
            TrackerKind.text => 1,
            TrackerKind.daily ||
            TrackerKind.weekly ||
            TrackerKind.limit ||
            TrackerKind.duration ||
            TrackerKind.counter ||
            TrackerKind.numeric => 3,
            _ => 2,
          }),
          reason: item.kind.label,
        );
        for (final choice in choices) {
          expect(source.views, contains(choice.view));
          expect(source.measures(choice.view), contains(choice.measure));
        }
      }
      expect(
        facts.trackers.trackers.expand(
          (item) => trackerPresets(WidgetSource.tracker(item)),
        ),
        hasLength(23),
      );
      final source = WidgetSource.tracker(tracker);
      expect(
        trackerPresets(source).map((preset) => (preset.label, preset.measure)),
        [
          ('Completion rate', WidgetMeasure.rate),
          ('Total completions', WidgetMeasure.individualCompletions),
          ('Current streak', WidgetMeasure.currentStreak),
        ],
      );
      const chart = (view: WidgetView.bar, measure: WidgetMeasure.positive);
      final snapshot = widgetSnapshot(
        AnalyticsWidgetDefinition(
          sourceId: source.id,
          view: chart.view,
          measure: chart.measure,
        ),
        source,
        stats,
        dates(0, 10),
        StatsPeriod.last30,
      );
      expect(snapshot.series.map((item) => item.label), ['Completed', 'Goal']);
      expect(snapshot.series.first.values, [1, 0]);
      expect(snapshot.series.last.values, [3, 3]);
    },
  );

  for (final count in [0, 1, 3]) {
    testWidgets('Archive remains reachable with $count active trackers', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(410, 1350));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => day(5));
      for (var index = 0; index < count; index++) {
        await repo.create(draft(TrackerKind.duration, title: 'Active $index'));
      }
      await repo.create(draft(TrackerKind.time, title: 'Morning log'));
      await repo.archive((await repo.read()).trackers.last.id);
      final facts = await ReviewWorkspace(
        TaskRepository(db),
        repo,
        ReviewRepository(db),
      ).read();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: InsightsPage(facts, day(5), (_) {}, db),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add widget'));
      await tester.pumpAndSettle();
      expect(
        find.text('Your trackers'),
        count == 0 ? findsNothing : findsOneWidget,
      );
      expect(find.text('More active trackers'), findsNothing);
      expect(find.text('Morning log'), findsNothing);
      await tester.tap(find.text('Show archived trackers'));
      await tester.pumpAndSettle();
      expect(find.text('Morning log'), findsOneWidget);
      await tester.tap(find.text('Morning log'));
      await tester.pumpAndSettle();
      expect(find.text('Average time'), findsOneWidget);
      expect(find.text('Time over time'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Gallery quick adds templates and respects the layout draft', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final trackerRepo = TrackerRepository(db);
    await trackerRepo.create(
      draft(
        TrackerKind.duration,
        title: 'Очень длинное название учебного трекера',
      ),
    );
    final facts = await ReviewWorkspace(
      TaskRepository(db),
      trackerRepo,
      ReviewRepository(db),
    ).read();
    final tracker = facts.trackers.trackers.single;
    final config = AnalyticsConfig(db);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: InsightsPage(facts, day(2), (_) {}, db),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> openFilteredGallery() async {
      await tap(find.text('Add widget'));
      await tester.enterText(find.byType(TextField), tracker.title);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('Customize Insights'));
    expect(find.text('Add widget'), findsOneWidget);
    await openFilteredGallery();
    await tap(find.byTooltip('Add Total duration'));
    expect(find.byTooltip('Remove from Insights'), findsOneWidget);
    await tap(find.byTooltip('Add Duration over time'));
    expect(find.byTooltip('Remove from Insights'), findsNWidgets(2));
    expect(await config.definitions(), isEmpty);
    await tap(find.byTooltip('Close widget gallery'));
    await tap(find.text('Cancel'));
    expect(await config.placements(false), isEmpty);

    await db.customStatement("""
      CREATE TRIGGER reject_widget_placement
        BEFORE INSERT ON analytics_preferences
        WHEN NEW.name = 'widget.placements.android'
        BEGIN SELECT RAISE(ABORT, 'placement failed'); END
      """);
    await openFilteredGallery();
    await tap(find.byTooltip('Add Total duration'));
    expect(
      find.text('Could not save widget changes. Try again.'),
      findsOneWidget,
    );
    expect(find.byTooltip('Remove from Insights'), findsNothing);
    expect(await config.definitions(), isEmpty);
    await db.customStatement('DROP TRIGGER reject_widget_placement');
    await tap(find.byTooltip('Add Total duration'));
    expect(find.byTooltip('Remove from Insights'), findsOneWidget);
    final firstPreset = (await config.definitions()).single;
    await tap(find.byTooltip('Remove from Insights'));
    expect((await config.placements(false)).single.hidden, isTrue);
    expect((await config.definitions()).single.id, firstPreset.id);
    await tap(find.byTooltip('Add Total duration'));
    expect((await config.placements(false)).single.hidden, isFalse);
    expect((await config.definitions()).single.id, firstPreset.id);
    await tap(find.byTooltip('Close widget gallery'));
    await tap(find.byTooltip('Customize Insights'));
    await openFilteredGallery();
    await tap(find.byTooltip('Add Duration over time'));
    await tap(find.byTooltip('Close widget gallery'));
    await tap(find.text('Done'));
    expect(await config.definitions(), hasLength(2));
    expect(await config.placements(false), hasLength(2));
    final saved = (await config.definitions()).first;
    final placements = await config.placements(false);
    await config.savePlacements(false, [
      placements.first.copyWith(hidden: true),
      placements.last,
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: InsightsPage(facts, day(2), (_) {}, db),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openFilteredGallery();
    await tap(find.byTooltip('Add Total duration'));
    expect((await config.placements(false)).first.id, saved.id);
    expect((await config.placements(false)).first.hidden, isFalse);
    expect(await config.definitions(), hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'My widgets toggles one placement and keeps goal, pin and scroll state',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(410, 770));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final config = AnalyticsConfig(db);
      final goal = AnalyticsWidgetDefinition(
        id: 'my-goal',
        sourceId: GeneralSource.tasks.id,
        view: WidgetView.goal,
        measure: WidgetMeasure.total,
        title: 'Pinned goal',
        goal: 20,
        period: StatsPeriod.custom,
        range: dates(0, 8),
      );
      final pin = ChartPin(
        id: 'today-goal',
        definitionId: goal.id,
        period: StatsPeriod.custom,
        range: dates(0, 8),
        chart: ChartKind.line,
        platform: 'android',
      );
      for (var index = 0; index < 8; index++) {
        await config.putDefinition(
          AnalyticsWidgetDefinition(
            id: 'manual-$index',
            sourceId: GeneralSource.tasks.id,
            view: WidgetView.metric,
            measure: WidgetMeasure.total,
            title: 'Custom count $index',
          ),
        );
      }
      await config.saveWidget(goal, pin: pin);
      final goalPlacement = WidgetPlacement(
        id: goal.id,
        width: PanelWidth.wide,
        period: StatsPeriod.month,
      );
      await config.savePlacements(false, [
        const WidgetPlacement(id: 'manual-0', width: PanelWidth.single),
        goalPlacement,
      ]);
      final tasks = TaskRepository(db);
      final facts = await ReviewWorkspace(
        tasks,
        TrackerRepository(db),
        ReviewRepository(db),
      ).read();
      await tasks.add(day(0), [const TaskDraft('Preserved task')]);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: InsightsPage(facts, day(2), (_) {}, db),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Add widget'));
      await tap(find.text('My widgets'));
      final scroll = find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first;
      final visible = find.widgetWithText(ListTile, 'Custom count 0');
      expect(
        find.descendant(
          of: visible,
          matching: find.byTooltip('Remove from Insights'),
        ),
        findsOneWidget,
      );
      final goalRow = find.widgetWithText(ListTile, 'Pinned goal');
      await tester.scrollUntilVisible(goalRow, 250, scrollable: scroll);
      final remove = find.descendant(
        of: goalRow,
        matching: find.byTooltip('Remove from Insights'),
      );
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      final offset = tester.state<ScrollableState>(scroll).position.pixels;
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(scroll).position.pixels, offset);
      final placements = await config.placements(false);
      expect(placements.first.hidden, isFalse);
      expect(
        placements.last.toJson(),
        goalPlacement.copyWith(hidden: true).toJson(),
      );
      expect((await config.pins()).single.toJson(), pin.toJson());
      expect((await config.definitions()).last.toJson(), goal.toJson());
      await tap(find.byTooltip('Add Pinned goal'));
      expect(
        (await config.placements(false)).last.toJson(),
        goalPlacement.toJson(),
      );
      expect((await tasks.read()).on(day(0)), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('General toggle restores built-in width and layout order', (
    tester,
  ) async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final config = AnalyticsConfig(db);
    final layout = [
      (panel: AnalyticsPanel.perfect, width: PanelWidth.full),
      (panel: AnalyticsPanel.completion, width: PanelWidth.wide),
      (panel: AnalyticsPanel.adherence, width: PanelWidth.single),
    ];
    await config.saveOverview(false, layout);
    final facts = await ReviewWorkspace(
      TaskRepository(db),
      TrackerRepository(db),
      ReviewRepository(db),
    ).read();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: InsightsPage(facts, day(2), (_) {}, db),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add widget'));
    await tester.pumpAndSettle();
    final row = find.widgetWithText(ListTile, 'Task completion');
    await tester.tap(
      find.descendant(
        of: row,
        matching: find.byTooltip('Remove from Insights'),
      ),
    );
    await tester.pumpAndSettle();
    expect((await config.overview(false)).tiles, [layout.first, layout.last]);
    expect(await config.hiddenPanels(false), [layout[1]]);
    await tester.tap(find.byTooltip('Add Task completion'));
    await tester.pumpAndSettle();
    expect((await config.overview(false)).tiles, layout);
    expect(await config.hiddenPanels(false), isEmpty);
  });

  testWidgets(
    'Every visualization renders real values and goal widgets leave tracker facts intact',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => day(4));
      final tasks = TaskRepository(db);
      final workspace = ReviewWorkspace(tasks, repo, ReviewRepository(db));
      await repo.create(draft(TrackerKind.duration));
      await repo.create(draft(TrackerKind.text));
      final [duration, journal] = (await repo.read()).trackers;
      await repo.setValue(duration.id, day(0), 0);
      await repo.setValue(duration.id, day(1), 23);
      await repo.setValue(duration.id, day(2), 47);
      await repo.setValue(journal.id, day(2), 'Journal text');
      await tasks.add(day(1), [const TaskDraft('Planning record')]);
      await tasks.complete((await tasks.read()).on(day(1)).single, true);
      final facts = await workspace.read();
      final stats = Statistics(facts, day(3));
      final time = WidgetSource.tracker(duration),
          text = WidgetSource.tracker(journal);
      expect(text.views, isNot(contains(WidgetView.line)));
      expect(text.measures(WidgetView.metric), [WidgetMeasure.count]);
      expect(time.views, contains(WidgetView.cumulative));
      final selected = dates(1, 3);

      for (final view in WidgetView.values) {
        final source = view == WidgetView.journal ? text : time;
        final definition = AnalyticsWidgetDefinition(
          sourceId: source.id,
          view: view,
          measure: source.measures(view).first,
          goal: view == WidgetView.goal ? 30 : null,
          upperLimit: view == WidgetView.goal,
          ring: view == WidgetView.goal,
          comparisonMetrics: view == WidgetView.comparison
              ? [
                  (
                    sourceId: GeneralSource.taskRate.id,
                    measure: WidgetMeasure.rate,
                  ),
                ]
              : [],
        );
        expect(source.views, contains(view));
        expect(
          AnalyticsWidgetDefinition.parse(definition.toJson())!.toJson(),
          definition.toJson(),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AnalyticsWidgetCard(
                  definition,
                  stats,
                  selected,
                  StatsPeriod.day,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: view.name);
        if (view == WidgetView.goal) {
          expect(find.byType(CircularProgressIndicator), findsOneWidget);
          expect(find.text('0.67h over limit'), findsOneWidget);
        }
        if (view == WidgetView.comparison) {
          final results = widgetSnapshot(
            definition,
            time,
            stats,
            selected,
            StatsPeriod.day,
          );
          expect(results.comparisonRows.map((row) => row.unit), ['min', '%']);
          expect(results.comparisonRows.last.current, 100);
          expect(results.comparisonRows.last.previous, isNull);
        }
      }
      expect(
        (await repo.read()).entries[duration.id]!.values.map(
          (entry) => entry.value,
        ),
        containsAll([0, 23, 47]),
      );
      expect((await workspace.read()).on(day(1)).completeTasks, 1);
    },
  );

  test(
    'Rolling calendar presets use 30 dates and compare adjacent equal windows',
    () {
      final now = DateTime(2026, 12, 9);
      final period = StatsPeriod.last30;
      final span = period.span(now, monday, now);
      expect(span, (start: DateTime(2026, 11, 10), end: now));
      expect(period.shift(now, -1), DateTime(2026, 11, 9));
      final previous = period.comparison(span, now)!.previous;
      expect(calendarDays(previous), 30);
      expect(previous.end, DateTime(2026, 11, 9));
      expect(widgetBuckets(span, WidgetGrouping.auto), hasLength(30));
      expect(
        widgetBuckets(span, WidgetGrouping.week).first.end.weekday,
        DateTime.sunday,
      );
    },
  );

  test('Computed values normalize units, retain zeros, and recalculate after edits', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TrackerRepository(db, clock: () => day(5));
    final workspace = ReviewWorkspace(
      TaskRepository(db),
      repo,
      ReviewRepository(db),
    );
    TrackerDraft limit(String title, TrackerUnit unit) => TrackerDraft(
      title: title,
      kind: TrackerKind.limit,
      icon: TrackerIcon.check,
      unit: unit,
      start: monday,
      limit: 500,
    );
    await repo.create(limit('Water A', TrackerUnit.milliliters));
    await repo.create(limit('Water B', TrackerUnit.liters));
    await repo.create(draft(TrackerKind.numeric));
    final [left, right, weight] = (await repo.read()).trackers;
    expect(ComputedSource.compatible(left, weight), isFalse);
    expect(ComputedSource.compatible(left, left), isFalse);
    await repo.setValue(left.id, day(0), 0);
    await repo.setValue(right.id, day(0), 0);
    await repo.setValue(left.id, day(1), 200);
    await repo.setValue(left.id, day(2), 500);
    await repo.setValue(right.id, day(2), 1);

    final initial = Statistics(await workspace.read(), day(4));
    for (final (operation, expected) in [
      (ComputedOperation.sum, 1500),
      (ComputedOperation.difference, -500),
      (ComputedOperation.mean, 750),
    ]) {
      final item = ComputedSource(
        title: 'Combined',
        leftId: left.id,
        rightId: right.id,
        operation: operation,
      );
      final parsed = ComputedSource.parse(item.toJson())!;
      expect(parsed.series(initial, dates(0, 3)), [
        (day: day(0), value: 0.0),
        (day: day(2), value: expected.toDouble()),
      ]);
    }
    final computed = ComputedSource(
      title: 'Combined',
      leftId: left.id,
      rightId: right.id,
      operation: ComputedOperation.sum,
    );
    final source = WidgetSource.fromComputed(computed, left.unit);
    final definition = AnalyticsWidgetDefinition(
      sourceId: computed.sourceId,
      view: WidgetView.line,
      measure: WidgetMeasure.total,
    );
    final before = widgetSnapshot(
      definition,
      source,
      initial,
      dates(0, 3),
      StatsPeriod.last30,
    );
    expect(before.points.map((point) => point.value), [0, null, 1500, null]);
    expect(before.toJson()['unit'], 'mL');
    expect(before.toJson()['noData'], false);
    expect(
      AnalyticsWidgetDefinition.parse(definition.toJson())?.toJson(),
      definition.toJson(),
    );
    await repo.setValue(right.id, day(2), 2);
    final revised = Statistics(await workspace.read(), day(4));
    final after = widgetSnapshot(
      definition,
      source,
      revised,
      dates(0, 3),
      StatsPeriod.last30,
    );
    expect(after.value, 2500);
    expect(source.value(revised, dates(3, 5), WidgetMeasure.total), isNull);
  });
}
