import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/day.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/insights/analytics_config.dart';
import 'package:odin/features/insights/analytics_panels.dart';
import 'package:odin/features/insights/charts.dart';
import 'package:odin/features/insights/pin_editor.dart';
import 'package:odin/features/insights/statistics.dart';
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

TrackerDraft draft(TrackerKind kind, {int target = 1}) => TrackerDraft(
  title: kind.label,
  kind: kind,
  icon: TrackerIcon.check,
  unit: kind.units.first,
  start: monday,
  target: target,
);

void main() {
  test('Weighted task completion preserves transfers, excludes future plans and re-reads edited facts', () async {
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
    await tasks.move(day(0), day(5), {items[1].id});
    final initial = Statistics(await workspace.read(), day(2));
    final result = initial.totals(dates(0, 6));
    expect(result.tasks, (planned: 4, completed: 2, moved: 1));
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
  });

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
      TrackerKind.boolean,
      TrackerKind.daily,
      TrackerKind.weekly,
      TrackerKind.numeric,
    ]) {
      await repo.create(draft(kind));
    }
    final [boolean, daily, weekly, numeric] = (await repo.read()).trackers;
    await repo.setValue(boolean.id, day(0), true);
    await repo.setValue(weekly.id, day(0), true);
    await repo.setValue(daily.id, day(0), true);
    await repo.setValue(numeric.id, day(0), 0);
    await repo.edit(weekly.id, draft(TrackerKind.weekly, target: 3));
    await repo.setRest(day(1), RestScope.tasksAndHabits);
    clock = day(2);
    await repo.setFreeze(true, reason: '休息');
    await repo.setFreeze(false);
    await repo.archive(boolean.id);
    clock = day(14);
    await repo.setValue(weekly.id, day(7), true);
    await repo.setValue(weekly.id, day(8), true);
    await repo.setValue(weekly.id, day(9), true);
    final stats = Statistics(await workspace.read(), clock);
    final archived = stats.facts.trackers.trackers.singleWhere(
      (t) => t.id == boolean.id,
    );
    final boolStats = stats.tracker(archived, dates(0, 10));
    expect(
      (boolStats.positive, boolStats.eligible, boolStats.entries.length),
      (1, 3, 1),
    );
    expect(stats.tracker(daily, dates(0, 3)).eligible, 2);
    expect(stats.tracker(numeric, dates(0, 3)).numbers.single.value, 0);
    expect(stats.tracker(numeric, dates(1, 3)).average, isNull);
    final weeks = stats.tracker(weekly, dates(0, 13)).weeks;
    expect(weeks.map((w) => (w.count, w.target, w.frozen, w.eligible)), [
      (1, 1, true, false),
      (3, 3, false, true),
    ]);
    expect(stats.totals(dates(0, 13)).weeklyMet, 1);
  });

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
      await tap(find.text('Customize Insights'));
      await tap(find.byTooltip('Customize Observations'));
      await tap(find.text('Hide panel'));
      await tap(find.text('Done'));
      expect(
        (await AnalyticsConfig(
          db,
        ).layout()).any((tile) => tile.panel == AnalyticsPanel.observations),
        isFalse,
      );
      await tap(find.byTooltip('Pin to dashboard'));
      await tap(find.text('Pin to Today'));
      await tap(find.text('Today').first);
      expect(
        find.descendant(
          of: find.byType(PinnedStatistics),
          matching: find.text('Task completion'),
        ),
        findsOneWidget,
      );
      expect((await AnalyticsConfig(db).pins()).single.chart, ChartKind.bar);
    },
  );
}
