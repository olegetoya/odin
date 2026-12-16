import 'package:odin/app/adaptive_card_layout.dart' show CardKind;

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
import 'package:odin/features/goals/goal.dart';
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
      limit: kind.threshold ? 10 : null,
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
    await db.customStatement(
      "INSERT INTO legacy_habit_protection VALUES ('2026-12-08')",
    );
    clock = day(2);
    await repo.setFreeze(true, reason: '休息');
    await repo.archive(counter.id);
    clock = day(3);
    await repo.setFreeze(false);
    clock = day(7);
    await repo.edit(weekly.id, draft(TrackerKind.weekly, target: 3));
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
    'Minimum evaluates zero, equality, gaps and historical thresholds',
    () async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      var clock = day(0);
      final repo = TrackerRepository(db, clock: () => clock);
      final workspace = ReviewWorkspace(
        TaskRepository(db),
        repo,
        ReviewRepository(db),
      );
      TrackerDraft minimum(int value) => TrackerDraft(
        title: 'Water',
        kind: TrackerKind.minimum,
        icon: TrackerIcon.water,
        unit: TrackerUnit.count,
        start: day(0),
        limit: value,
      );
      await repo.create(minimum(3));
      final tracker = (await repo.read()).trackers.single;
      clock = day(4);
      await repo.edit(tracker.id, minimum(5));
      clock = day(8);
      for (final (offset, value) in [
        (0, 0),
        (1, 3),
        (2, 4),
        (4, 4),
        (5, 5),
        (6, 7),
        (7, 6),
      ]) {
        await repo.setValue(tracker.id, day(offset), value);
      }
      final stats = Statistics(await workspace.read(), clock);
      final source = WidgetSource.tracker(tracker);
      final span = dates(0, 8);
      final presets = trackerPresets(source);
      expect(presets.map((item) => item.label), [
        'Value over time',
        'Target adherence',
        'Current streak',
        'Best streak',
      ]);
      final chart = widgetSnapshot(
        AnalyticsWidgetDefinition(
          sourceId: source.id,
          view: presets.first.view,
          measure: presets.first.measure,
          grouping: WidgetGrouping.day,
          showLimit: true,
        ),
        source,
        stats,
        span,
        StatsPeriod.last30,
      );
      expect(chart.points.map((point) => point.value), [
        0,
        3,
        4,
        null,
        4,
        5,
        7,
        6,
        null,
      ]);
      expect(chart.series.last.label, 'Minimum');
      expect(chart.series.last.values, [3, 3, 3, 3, 5, 5, 5, 5, 5]);
      expect(source.value(stats, span, WidgetMeasure.violations), 2);
      expect(source.value(stats, span, WidgetMeasure.minimum), 0);
      expect(source.value(stats, span, WidgetMeasure.maximum), 7);
      expect(source.value(stats, span, WidgetMeasure.currentStreak), 3);
      final templates = goalTemplates(source);
      expect(templates.map((item) => item.label), [
        'Total amount',
        'Average amount',
        'Target adherence',
        'Target streak',
      ]);
      for (final (template, target, expected) in [
        (templates[0], 29.0, 29.0),
        (templates[1], 4.0, 29 / 7),
        (templates[2], 70.0, 500 / 7),
        (templates[3], 3.0, 3.0),
      ]) {
        final goal = Goal(
          sourceId: source.id,
          measure: template.measure,
          target: target,
          start: span.start,
          end: span.end,
          upper: template.measure.percentage || template.measure.streak,
        );
        expect(goal.upper, isFalse);
        expect(goal.evaluate(stats).value, closeTo(expected, 1e-8));
        expect(
          goal.evaluate(stats).status,
          isIn([GoalStatus.onTrack, GoalStatus.achieved]),
        );
      }
    },
  );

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

      await tap(find.text('Statistics'));
      await tap(find.byTooltip('Customize Statistics'));
      await tap(find.text('Reset to default'));
      await tap(find.text('Done'));
      expect(
        (await AnalyticsConfig(db).overview(false)).tiles,
        AnalyticsConfig.overviewDefaults(),
      );

      await tap(find.byTooltip('Task completion board options'));
      await tap(find.text('Pin to Today'));
      await tap(find.text('Today').first);
      expect(
        find.descendant(
          of: find.byType(PinnedStatistics),
          matching: find.text('Task completion board'),
        ),
        findsOneWidget,
      );
      final config = AnalyticsConfig(db);
      final pin = (await config.pins()).single;
      final definition = (await config.definitions()).single;
      expect(pin.definitionId, definition.id);
      expect(pin.period, StatsPeriod.last30);
      expect(definition.view, WidgetView.board);
      expect(await config.placements(false), isEmpty);
      await tap(find.byTooltip('Pinned card options'));
      await tap(find.text('Unpin from Today'));
      expect(await config.pins(), isEmpty);
      expect((await config.definitions()).single.id, definition.id);
      await tap(find.text('Statistics'));
      await tap(find.byTooltip('Customize Statistics'));
      await tap(find.text('Add standard panel'));
      await tap(
        find.widgetWithText(
          PopupMenuItem<AnalyticsPanel>,
          'Completed tasks chart',
        ),
      );
      await tap(find.text('Done'));
      expect(find.byTooltip('Completed tasks chart options'), findsOneWidget);
      expect(find.byTooltip('Task completion board options'), findsOneWidget);

      Future<void> changeBoard({bool commit = true}) async {
        await tap(find.byTooltip('Customize Statistics'));
        final board = find.byKey(
          const ValueKey((kind: CardKind.panel, value: 'board')),
        );
        if (board.evaluate().isEmpty) {
          await tap(find.text('Add standard panel'));
          await tap(
            find.widgetWithText(
              PopupMenuItem<AnalyticsPanel>,
              'Task completion board',
            ),
          );
        } else {
          await tap(
            find.descendant(
              of: board,
              matching: find.byTooltip('Remove from page'),
            ),
          );
        }
        await tap(find.text(commit ? 'Done' : 'Cancel'));
        expect(tester.takeException(), isNull);
      }

      await changeBoard(commit: false);
      expect(find.byTooltip('Task completion board options'), findsOneWidget);
      for (var i = 0; i < 2; i++) {
        await changeBoard();
        expect(find.byTooltip('Task completion board options'), findsNothing);
        await changeBoard();
        expect(find.byTooltip('Task completion board options'), findsOneWidget);
      }
      await tap(find.byTooltip('Customize Statistics'));
      await tap(find.text('Cancel'));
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
      expect(find.widgetWithText(MetricCard, 'Perfect days'), findsNothing);
      expect(find.widgetWithText(MetricCard, 'Completed tasks'), findsNothing);
      final adherence = tester.getRect(
        find.widgetWithText(MetricCard, 'Habit adherence'),
      );
      expect(adherence.width, closeTo(first.width, .01));
      expect(adherence.top, first.top);
      expect(adherence.height, first.height);
      final board = tester.getRect(
        find.widgetWithText(Panel, 'Task completion board'),
      );
      final habits = tester.getRect(
        find.widgetWithText(Panel, 'Habit performance'),
      );
      expect(board.top, greaterThan(first.bottom));
      expect(habits.top, greaterThan(board.bottom));
      expect(board.width, habits.width);
      expect(find.byType(DataChart), findsNothing);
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

  test(
    'Previous Statistics defaults upgrade and keep saved widget order',
    () async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final config = AnalyticsConfig(db);
      final defaults = AnalyticsConfig.overviewDefaults(windows: true);
      final previous = [
        (panel: AnalyticsPanel.completion, width: PanelWidth.single),
        (panel: AnalyticsPanel.adherence, width: PanelWidth.single),
        (panel: AnalyticsPanel.perfect, width: PanelWidth.single),
        (panel: AnalyticsPanel.completedTrend, width: PanelWidth.single),
        (panel: AnalyticsPanel.performance, width: PanelWidth.single),
      ];
      await config.saveOverview(true, previous);
      final previousIds = [
        for (final tile in previous) 'panel:${tile.panel.name}',
      ];
      final defaultIds = [
        for (final tile in defaults) 'panel:${tile.panel.name}',
      ];
      await config.saveOverviewOrder(true, previousIds);
      expect((await config.overview(true)).tiles, defaults);
      expect(await config.overviewOrder(true), defaultIds);

      AnalyticsWidgetDefinition definition(String id) =>
          AnalyticsWidgetDefinition(
            id: id,
            title: id,
            sourceId: GeneralSource.tasks.id,
            view: WidgetView.metric,
            measure: WidgetMeasure.total,
          );
      final a = definition('A');
      final b = definition('B');
      final c = definition('C');
      await config.saveWidget(
        a,
        placeOnWindows: true,
        pin: ChartPin.forWidget(a, true),
      );
      await config.saveWidget(
        b,
        placeOnWindows: true,
        pin: ChartPin.forWidget(b, true),
      );
      await config.saveOverviewOrder(true, [
        ...defaultIds,
        'widget:A',
        'widget:B',
      ]);
      await config.saveWidget(
        c,
        placeOnWindows: true,
        pin: ChartPin.forWidget(c, true),
      );
      expect(await config.overviewOrder(true), [
        ...defaultIds,
        'widget:C',
        'widget:A',
        'widget:B',
      ]);
      await config.saveWidget(
        a,
        placeOnWindows: true,
        pin: (await config.pinFor(
          a.id,
          true,
        ))!.copyWith(period: StatsPeriod.year),
      );
      expect(await config.overviewOrder(true), [
        ...defaultIds,
        'widget:C',
        'widget:A',
        'widget:B',
      ]);
      expect((await config.pins()).map((pin) => pin.definitionId), [
        'C',
        'B',
        'A',
      ]);

      await config.saveOverview(false, []);
      await config.saveWidget(a, placeOnWindows: false);
      await config.saveWidget(b, placeOnWindows: false);
      expect(await config.overviewOrder(false), ['widget:B', 'widget:A']);
      await config.deleteWidgets({c.id});
      expect(await config.overviewOrder(true), [
        ...defaultIds,
        'widget:A',
        'widget:B',
      ]);
    },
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
      (panel: AnalyticsPanel.completedTrend, width: PanelWidth.wide),
      (panel: AnalyticsPanel.completion, width: PanelWidth.full),
    ]);
    expect(await config.overviewOrder(true), [
      'panel:adherence',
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
      sourceId: 'tracker:study-duration',
      period: StatsPeriod.custom,
      range: dates(0, 3),
      view: WidgetView.line,
      measure: WidgetMeasure.total,
      title: 'Время учёбы',
    );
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
    final duplicate = AnalyticsWidgetDefinition.parse({
      ...definition.toJson(),
      'id': 'independent',
    })!;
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
    expect((await saved.definitions()).map((item) => item.toJson()), [
      definition.toJson(),
      duplicate.toJson(),
    ]);
    expect(await saved.overviewOrder(true), [
      'widget:study',
      'panel:completion',
    ]);
    expect(await saved.overviewOrder(false), ['widget:independent']);
    expect((await saved.placements(false)).single.id, duplicate.id);
    expect(
      (await saved.definitions()).map((item) => item.title),
      everyElement(definition.title),
    );
    expect((await saved.pins()).map((pin) => pin.toJson()), [
      pin.toJson(),
      oldPin.toJson(),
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
    expect(find.text('Study +1 more'), findsOneWidget);
    await tap(find.text('Study +1 more'));
    await tap(find.widgetWithText(CheckboxListTile, 'Study'));
    await tap(find.widgetWithText(CheckboxListTile, 'Weight'));
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Confirm sources'),
          )
          .onPressed,
      isNull,
    );
    await tap(find.widgetWithText(CheckboxListTile, 'Weight'));
    await tap(find.widgetWithText(CheckboxListTile, 'Study'));
    await tap(find.text('Confirm sources'));
    await tap(find.widgetWithText(FilledButton, 'Save changes'));
    expect(result!.definition.id, definition.id);
    expect(result!.definition.sourceId, weight.id);
    expect(result!.definition.view, WidgetView.comparison);
    expect(result!.definition.comparisonMetrics.single.sourceId, study.id);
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

  testWidgets(
    'Activity Board pages back to the first selected date at phone width',
    (tester) async {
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
      Future<void> board() async {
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
                    openDay: (date) => opened = date,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await board();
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
    },
  );

  testWidgets(
    'Gallery creates and edits widgets, manages Today pins and undoes reset',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final tasks = TaskRepository(db);
      final trackers = TrackerRepository(db);
      final workspace = ReviewWorkspace(tasks, trackers, ReviewRepository(db));
      await tasks.add(monday, [const TaskDraft('Recorded task')]);
      await trackers.create(draft(TrackerKind.counter, title: 'Reading'));
      await trackers.create(draft(TrackerKind.rating, title: 'Old rating'));
      await trackers.archive((await trackers.read()).trackers.last.id);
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
      expect(find.text('Add'), findsOneWidget);
      await tap(find.text('Add'));
      expect(find.text('Add to Statistics'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Goal'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Statistic'), findsOneWidget);
      await tap(find.text('Cancel'));
      expect(find.text('Add to Statistics'), findsNothing);
      await tap(find.text('Add'));
      await tap(find.text('Statistic'));
      expect(
        find.widgetWithText(OutlinedButton, 'Create from scratch'),
        findsOneWidget,
      );
      await tap(find.text('Create from scratch'));
      expect(find.text('New statistic'), findsOneWidget);
      await tap(find.widgetWithText(InkWell, 'What to track'));
      expect(find.text('Search trackers'), findsOneWidget);
      expect(find.text('Your trackers'), findsNothing);
      expect(find.text('Tasks'), findsNothing);
      expect(find.text('Habits'), findsNothing);
      expect(find.text('Daily performance'), findsNothing);
      expect(find.text('Rating · Archived'), findsOneWidget);
      await tap(find.widgetWithText(ListTile, 'Reading').hitTestable());
      expect(find.text('Display as'), findsOneWidget);
      expect(find.text('Single value'), findsOneWidget);
      final title = find.widgetWithText(TextField, 'Widget title (optional)');
      expect(title, findsOneWidget);
      expect(find.text('Advanced settings'), findsNothing);
      await tester.ensureVisible(title);
      await tester.enterText(title, 'My tasks');
      final pinToggle = find.widgetWithText(CheckboxListTile, 'Pin to Today');
      await tap(pinToggle);
      await db.customStatement("""
        CREATE TRIGGER reject_widget_creation
          BEFORE INSERT ON analytics_preferences
          WHEN NEW.name = 'widget.definitions'
          BEGIN SELECT RAISE(ABORT, 'definition failed'); END
        """);
      await tap(find.widgetWithText(FilledButton, 'Create'));
      final config = AnalyticsConfig(db);
      expect(
        find.text('Could not save your changes. Try again.'),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(title).controller!.text, 'My tasks');
      expect(await config.definitions(), isEmpty);
      expect(await config.pins(), isEmpty);
      await db.customStatement('DROP TRIGGER reject_widget_creation');
      await tap(find.widgetWithText(FilledButton, 'Create'));
      expect(await config.pins(), hasLength(1));
      expect(find.byTooltip('Close widget gallery'), findsNothing);
      expect(find.text('1 statistic added'), findsOneWidget);
      await tap(find.byTooltip('My tasks options'));
      expect(find.text('Unpin from Today'), findsOneWidget);
      await tap(find.text('Edit widget'));
      expect(find.text('Display as'), findsNothing);
      expect(find.text('What to track'), findsNothing);
      expect(tester.widget<CheckboxListTile>(pinToggle).value, isTrue);
      final settingsTitle = find.widgetWithText(TextField, 'Widget title');
      await tester.ensureVisible(settingsTitle);
      await tester.enterText(settingsTitle, 'Edited task count');
      await tap(pinToggle);
      await tap(find.widgetWithText(FilledButton, 'Save changes'));
      expect(await config.pins(), isEmpty);
      final options = find.byTooltip('Edited task count options');
      await tap(options);
      expect(find.text('Duplicate'), findsNothing);
      expect(find.text('Expand'), findsNothing);
      await tap(find.text('Pin to Today'));
      expect(await config.pins(), hasLength(1));
      await tap(options);
      await tap(find.text('Edit widget'));
      await tap(pinToggle);
      await tap(find.text('Cancel'));
      expect(await config.pins(), hasLength(1));
      await tap(options);
      await tap(find.text('Unpin from Today'));
      expect(await config.pins(), isEmpty);
      await tap(options);
      await tap(find.text('Edit widget'));
      await tap(pinToggle);
      await tap(find.widgetWithText(FilledButton, 'Save changes'));
      expect(await config.pins(), hasLength(1));
      await tap(options);
      await tap(find.text('Unpin from Today'));
      expect(await config.pins(), isEmpty);

      expect(await config.definitions(), hasLength(1));
      expect(await config.placements(false), hasLength(1));
      await tap(find.byTooltip('Customize Statistics'));
      await tap(find.text('Reset to default'));
      await tap(find.text('Done'));
      expect(await config.placements(false), isEmpty);
      expect(await config.definitions(), isEmpty);
      await tap(find.text('Undo'));
      expect(await config.placements(false), hasLength(1));
      expect(await config.definitions(), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Gallery has tracker templates first and preserves tracker order and archive access',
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

      await tap(find.text('Add'));
      await tap(find.text('Statistic'));
      expect(find.text('Use a template'), findsOneWidget);
      expect(find.text('General'), findsNothing);
      expect(find.text('My widgets'), findsNothing);
      expect(find.byType(TextField), findsNothing);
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
      await tester.ensureVisible(find.text('Create from scratch'));
      expect(find.text('or'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'Tracker presets use supported measures and weekly trends are unavailable',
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
      for (final item in facts.trackers.trackers) {
        final source = WidgetSource.tracker(item);
        final choices = trackerPresets(source);
        expect(
          choices,
          hasLength(switch (item.kind) {
            TrackerKind.daily ||
            TrackerKind.weekly ||
            TrackerKind.limit ||
            TrackerKind.duration ||
            TrackerKind.counter ||
            TrackerKind.numeric => 3,
            TrackerKind.minimum => 4,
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
        hasLength(26),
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
      expect(source.views, [
        WidgetView.metric,
        WidgetView.comparison,
        WidgetView.board,
      ]);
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
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Statistic'));
      await tester.pumpAndSettle();
      expect(find.text('Use a template'), findsOneWidget);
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

    Finder action(String label) =>
        find.byWidgetPredicate((w) => w is Tooltip && w.message == label);

    Future<void> openTrackerTemplates() async {
      await tap(find.text('Add'));
      await tap(find.text('Statistic'));
      await tap(find.text(tracker.title));
    }

    await db.customStatement("""
      CREATE TRIGGER reject_widget_placement
        BEFORE INSERT ON analytics_preferences
        WHEN NEW.name = 'widget.placements.android'
        BEGIN SELECT RAISE(ABORT, 'placement failed'); END
      """);
    await openTrackerTemplates();
    await tap(action('Add Total duration'));
    expect(
      find.text('Could not save your changes. Try again.'),
      findsOneWidget,
    );
    expect(await config.definitions(), isEmpty);
    await db.customStatement('DROP TRIGGER reject_widget_placement');

    await tap(action('Add Total duration'));
    await tap(action('Add Duration over time'));
    expect(await config.definitions(), hasLength(2));
    expect(find.text('Undo'), findsNothing);
    await tap(action('Remove from this session').first);
    expect(await config.definitions(), hasLength(1));
    await tap(find.text('Done'));
    expect(find.text('1 statistic added'), findsOneWidget);
    await tap(find.text('Undo'));
    expect(await config.definitions(), isEmpty);

    await openTrackerTemplates();
    await tap(action('Add Total duration'));
    await tap(find.text('Done'));
    final saved = (await config.definitions()).single;
    final placement = (await config.placements(false)).single;
    await config.savePlacements(false, [placement.copyWith(hidden: true)]);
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
    await openTrackerTemplates();
    await tap(action('Add Total duration'));
    await tap(action('Add Duration over time'));
    expect(await config.definitions(), hasLength(2));
    await tap(find.text('Done'));
    expect(find.text('2 statistics added'), findsOneWidget);
    await tap(find.text('Undo'));
    expect((await config.placements(false)).single.hidden, isTrue);
    expect((await config.definitions()).single.id, saved.id);

    await openTrackerTemplates();
    await tap(action('Add Total duration'));
    await tap(action('Add Duration over time'));
    final later = (await config.definitions()).first;
    await config.putDefinition(
      AnalyticsWidgetDefinition.parse(
        later.toJson()..['title'] = 'Changed after creation',
      )!,
    );
    await tap(find.text('Done'));
    await tap(find.text('Undo'));
    expect(await config.definitions(), hasLength(2));
    expect((await config.placements(false)).first.hidden, isFalse);
    expect(tester.takeException(), isNull);
  });

  test('Removing a Statistics placement preserves pins, legacy definitions and other layouts', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final config = AnalyticsConfig(db);
    final visible = AnalyticsWidgetDefinition(
      id: 'visible',
      sourceId: GeneralSource.tasks.id,
      view: WidgetView.metric,
      measure: WidgetMeasure.total,
    );
    final legacy = AnalyticsWidgetDefinition.parse({
      ...visible.toJson(),
      'id': 'legacy',
    })!;
    await config.putDefinition(legacy);
    final pin = ChartPin(
      definitionId: visible.id,
      period: StatsPeriod.week,
      chart: ChartKind.line,
      platform: 'android',
    );
    await config.saveWidget(visible, placeOnWindows: false, pin: pin);
    final placement = WidgetPlacement(
      id: visible.id,
      width: PanelWidth.wide,
      period: StatsPeriod.month,
    );
    await config.savePlacements(false, [placement]);
    await config.savePlacements(true, [placement]);
    final removal = await config.removeWidgets(false, {visible.id});
    expect(await config.placements(false), isEmpty);
    expect((await config.placements(true)).single.toJson(), placement.toJson());
    expect((await config.pins()).single.toJson(), pin.toJson());
    expect(
      (await config.definitions()).map((item) => item.id),
      containsAll([visible.id, legacy.id]),
    );
    expect(await config.undoWidgetRemoval(removal!), isTrue);
    expect(
      (await config.placements(false)).single.toJson(),
      placement.toJson(),
    );
  });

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
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('Customize Statistics'));
    await tap(find.text('Add standard panel'));
    await tap(
      find.widgetWithText(
        CheckedPopupMenuItem<AnalyticsPanel>,
        'Task completion',
      ),
    );
    expect((await config.overview(false)).tiles, layout);
    await tap(find.text('Done'));
    expect((await config.overview(false)).tiles, [layout.first, layout.last]);
    expect(await config.hiddenPanels(false), [layout[1]]);
    await tap(find.byTooltip('Customize Statistics'));
    await tap(find.text('Add standard panel'));
    await tap(
      find.widgetWithText(
        CheckedPopupMenuItem<AnalyticsPanel>,
        'Task completion',
      ),
    );
    await tap(find.text('Done'));
    expect((await config.overview(false)).tiles, layout);
    expect(await config.hiddenPanels(false), isEmpty);
  });

  testWidgets(
    'Every analytics visualization renders real values and leaves tracker facts intact',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => day(4));
      final tasks = TaskRepository(db);
      final workspace = ReviewWorkspace(tasks, repo, ReviewRepository(db));
      await repo.create(draft(TrackerKind.duration));
      final duration = (await repo.read()).trackers.single;
      await repo.setValue(duration.id, day(0), 0);
      await repo.setValue(duration.id, day(1), 23);
      await repo.setValue(duration.id, day(2), 47);
      await tasks.add(day(1), [const TaskDraft('Planning record')]);
      await tasks.complete((await tasks.read()).on(day(1)).single, true);
      final facts = await workspace.read();
      final stats = Statistics(facts, day(3));
      final time = WidgetSource.tracker(duration);
      final selected = dates(1, 3);

      for (final view in time.views) {
        final source = time;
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
}
