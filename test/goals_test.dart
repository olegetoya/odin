import 'package:odin/app/adaptive_card_layout.dart' show CardKind;

import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/app/obsidian.dart';
import 'package:odin/core/day.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/goals/goal.dart';
import 'package:odin/features/goals/goal_card.dart';
import 'package:odin/features/goals/goal_editor.dart';
import 'package:odin/features/goals/goal_repository.dart';
import 'package:odin/features/insights/analytics_config.dart';
import 'package:odin/features/insights/analytics_widget.dart';
import 'package:odin/features/insights/charts.dart';
import 'package:odin/features/insights/statistics.dart';
import 'package:odin/features/reviews/review_repository.dart';
import 'package:odin/features/reviews/review_workspace.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/today/dashboard_layout.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

class _Version12 extends OdinDatabase {
  _Version12(super.executor);
  @override
  int get schemaVersion => 12;
}

void main() {
  DateTime day(int offset, [int hour = 0]) =>
      DateTime(2026, 12, 7 + offset, hour);
  late OdinDatabase db;
  late TrackerRepository trackers;
  late TaskRepository tasks;
  late ReviewWorkspace workspace;
  late GoalRepository goals;

  setUp(() {
    db = OdinDatabase(NativeDatabase.memory());
    trackers = TrackerRepository(db, clock: () => day(5));
    tasks = TaskRepository(db);
    workspace = ReviewWorkspace(tasks, trackers, ReviewRepository(db));
    goals = GoalRepository(db);
  });
  tearDown(() => db.close());

  Future<Tracker> create(
    TrackerKind kind, {
    TrackerUnit? unit,
    num? limit,
    int? target,
  }) async {
    await trackers.create(
      TrackerDraft(
        title: kind.label,
        kind: kind,
        icon: TrackerIcon.chartLine,
        unit: unit ?? kind.units.first,
        start: day(0),
        target: target ?? TrackerDraft.defaultTarget,
        limit: limit,
      ),
    );
    return (await trackers.read()).trackers.last;
  }

  Future<Statistics> stats(DateTime time) async =>
      Statistics(await workspace.read(), time);

  test(
    'New goals and pins prepend while edits and archives preserve order',
    () async {
      Goal goal(String id) => Goal(
        id: id,
        title: id,
        sourceId: GeneralSource.tasks.id,
        start: day(0),
        target: 20,
        measure: WidgetMeasure.total,
      );
      final old = goal('old');
      await goals.save(old);
      final first = goal('first');
      final latest = goal('latest');
      await goals.create(first, windows: true, todayPin: true);
      final undo = await goals.create(latest, windows: true, todayPin: true);
      for (final windows in [false, true]) {
        expect((await goals.placements(windows)).map((item) => item.id), [
          'latest',
          'first',
          'old',
        ]);
      }
      await goals.save(
        first.update({'title': 'Edited'}),
        windows: true,
        place: true,
        todayPin: true,
        requireExisting: true,
      );
      expect((await goals.placements(true)).map((item) => item.id), [
        'latest',
        'first',
        'old',
      ]);
      final config = AnalyticsConfig(db);
      expect((await config.pins()).map((pin) => pin.definitionId), [
        'latest',
        'first',
      ]);
      expect(await undo(), isTrue);
      await goals.archive(old, await stats(day(3)), day(3));
      expect((await goals.placements(true)).map((item) => item.id), ['first']);
      expect(
        (await goals.read()).where((goal) => goal.archived).single.id,
        old.id,
      );
    },
  );

  test('20 goal templates and the approved eight-kind chart matrix', () async {
    const expected = [
      [true, false, false, false, true, true],
      [true, false, false, false, true, true],
      [true, true, true, true, true, true],
      [true, true, true, true, true, true],
      [true, true, true, true, true, true],
      [true, true, false, false, false, false],
      [true, true, true, true, true, true],
      [true, true, true, true, true, true],
    ];
    const order = [
      TrackerKind.daily,
      TrackerKind.weekly,
      TrackerKind.duration,
      TrackerKind.counter,
      TrackerKind.numeric,
      TrackerKind.time,
      TrackerKind.rating,
      TrackerKind.limit,
    ];
    const views = [
      WidgetView.metric,
      WidgetView.line,
      WidgetView.bar,
      WidgetView.distribution,
      WidgetView.comparison,
      WidgetView.board,
    ];
    var total = GeneralSource.values
        .expand((source) => goalTemplates(WidgetSource.general(source)))
        .length;
    expect(total, 3);
    for (final (index, kind) in order.indexed) {
      final tracker = await create(
        kind,
        target: kind == TrackerKind.weekly ? 2 : null,
        limit: kind.threshold ? 5 : null,
      );
      final source = WidgetSource.tracker(tracker);
      expect(
        views.map(source.views.contains),
        expected[index],
        reason: kind.name,
      );
      total += goalTemplates(source).length;
    }
    expect(total, 20);
  });

  test(
    'achievement grace survives re-evaluation and preserves Today placements',
    () async {
      final counter = await create(TrackerKind.counter);
      final source = WidgetSource.tracker(counter);
      final goal = Goal(
        sourceId: source.id,
        measure: WidgetMeasure.total,
        target: 3,
        start: day(1),
      );
      await trackers.setValue(counter.id, day(0), 30);
      expect(goal.evaluate(await stats(day(0))).status, GoalStatus.upcoming);
      expect(goal.evaluate(await stats(day(1))).value, isNull);
      await goals.save(goal, windows: false, todayPin: true, place: true);
      await goals.save(goal, windows: true, todayPin: true, place: true);
      await trackers.setValue(counter.id, day(1), 3);
      await goals.reconcile(await stats(day(1, 10)), day(1, 10));
      expect((await goals.read()).single.achievedAt, day(1, 10));
      await trackers.setValue(counter.id, day(1), 2);
      await goals.reconcile(await stats(day(2)), day(2));
      expect((await goals.read()).single.achievedAt, isNull);
      await trackers.setValue(counter.id, day(2), 1);
      await goals.reconcile(await stats(day(2, 10)), day(2, 10));
      final before = day(5, 10).subtract(const Duration(minutes: 1));
      await goals.reconcile(await stats(before), before);
      expect((await goals.read()).single.archived, isFalse);
      await goals.reconcile(await stats(day(5, 10)), day(5, 10));
      final archived = (await goals.read()).single;
      expect(archived.archived, isTrue);
      expect(archived.finalResult!.value, 3);
      final config = AnalyticsConfig(db);
      expect(await config.pins(), hasLength(2));
      for (final windows in [false, true]) {
        expect(await config.placements(windows), isEmpty);
        expect(await goals.placements(windows), isEmpty);
      }
      await trackers.setValue(counter.id, day(2), 100);
      expect(archived.evaluate(await stats(day(5))).value, 3);
      expect(await config.definitions(), isEmpty);
    },
  );

  test('finite average and budget finalize after the inclusive end; Extend keeps history', () async {
    final counter = await create(TrackerKind.counter);
    final source = WidgetSource.tracker(counter);
    final avg = Goal(
      sourceId: source.id,
      measure: WidgetMeasure.average,
      target: 4,
      start: day(0),
      end: day(1),
    );
    final budget = Goal(
      sourceId: source.id,
      measure: WidgetMeasure.total,
      target: 7,
      upper: true,
      start: day(0),
      end: day(1),
    );
    expect(avg.evaluate(await stats(day(2))).status, GoalStatus.expired);
    expect(avg.evaluate(await stats(day(2))).value, isNull);
    await trackers.setValue(counter.id, day(0), 0);
    expect(budget.evaluate(await stats(day(0))).status, GoalStatus.onTrack);
    await trackers.setValue(counter.id, day(1), 7);
    expect(avg.evaluate(await stats(day(1))).status, GoalStatus.belowTarget);
    expect(budget.evaluate(await stats(day(1))).status, GoalStatus.onTrack);
    await trackers.setValue(counter.id, day(2), 11);
    expect(avg.evaluate(await stats(day(2))).status, GoalStatus.expired);
    expect(budget.evaluate(await stats(day(2))).status, GoalStatus.achieved);
    final extended = avg.update({'end': dayKey(day(3))});
    expect(extended.id, avg.id);
    expect(extended.evaluate(await stats(day(2))).value, 6);
    expect(extended.evaluate(await stats(day(2))).status, GoalStatus.onTrack);
  });

  test(
    'ongoing average and upper budget use fixed periods and explicit zero',
    () async {
      final counter = await create(TrackerKind.counter);
      final source = WidgetSource.tracker(counter);
      final goal = Goal(
        sourceId: source.id,
        measure: WidgetMeasure.total,
        target: 5,
        upper: true,
        start: day(1),
        period: GoalPeriod.week,
      );
      await trackers.setValue(counter.id, day(0), 9);
      await trackers.setValue(counter.id, day(1), 0);
      expect(goal.evaluate(await stats(day(3))).value, 0);
      expect(goal.evaluate(await stats(day(3))).status, GoalStatus.onTrack);
      expect(goal.evaluate(await stats(day(7))).range.start, day(7));
      expect(goal.evaluate(await stats(day(7))).status, GoalStatus.noData);
      expect(goal.reconcile(await stats(day(7)), day(7)).archived, isFalse);
    },
  );

  test('a weekly goal cannot reuse marks before its start; longest streak survives a break', () async {
    final weekly = await create(TrackerKind.weekly, target: 2);
    final source = WidgetSource.tracker(weekly);
    final goal = Goal(
      sourceId: source.id,
      measure: WidgetMeasure.bestStreak,
      target: 1,
      start: day(1),
    );
    await trackers.setValue(weekly.id, day(0), true);
    await trackers.setValue(weekly.id, day(1), true);
    expect(goal.evaluate(await stats(day(2))).status, GoalStatus.active);
    await trackers.setValue(weekly.id, day(2), true);
    final first = goal.reconcile(await stats(day(3)), day(3));
    expect(first.achievedAt, day(2));
    expect(first.evaluate(await stats(day(15))).value, 1);
  });

  test('v12 upgrade keeps facts, converts analyses and lifts each valid legacy goal once', () async {
    final directory = await Directory.systemTemp.createTemp(
      'odin-goal-upgrade-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/old.sqlite');
    final old = _Version12(NativeDatabase(file));
    final repo = TrackerRepository(old, clock: () => day(5));
    await repo.create(
      TrackerDraft(
        title: 'Counter',
        kind: TrackerKind.counter,
        icon: TrackerIcon.chartLine,
        unit: TrackerUnit.count,
        start: day(0),
      ),
    );
    final tracker = (await repo.read()).trackers.single;
    await repo.setValue(tracker.id, day(1), 4);
    await old.customStatement(
      "INSERT INTO trackers SELECT 'retired', 'Retired', 'text', icon, unit, start_day, archived_day, position, revision, deleted FROM trackers WHERE id = ?",
      [tracker.id],
    );
    final source = 'tracker:${tracker.id}';
    await old.customStatement(
      "INSERT INTO tracker_entries(id, tracker_id, day, value_json, revision, deleted) VALUES ('retired-entry', 'retired', '2026-12-07', ?, 'fixture', 0)",
      [jsonEncode('obsolete')],
    );
    Map<String, Object?> definition(
      String id,
      String view, {
      String? from,
      String measure = 'total',
    }) => {
      'version': 1,
      'id': id,
      'source': from ?? source,
      'view': view,
      'measure': measure,
    };
    final config = AnalyticsConfig(old);
    await old.customStatement(
      'INSERT INTO analytics_preferences VALUES (?, ?)',
      [
        'widget.definitions',
        jsonEncode([
          definition('curve', 'cumulative'),
          definition('board', 'heatmap'),
          definition('history', 'history'),
          definition('retired', 'journal', from: 'tracker:retired'),
          {
            ...definition('mixed', 'comparison', from: 'computed:old'),
            'comparisonMetrics': [
              {'source': source, 'measure': 'total'},
            ],
          },
          {
            ...definition('goal', 'goal'),
            'title': 'Count target',
            'goal': 6,
            'start': dayKey(day(0)),
            'end': dayKey(day(7)),
            'period': 'custom',
            'ring': true,
          },
        ]),
      ],
    );
    await old.customStatement(
      'INSERT INTO analytics_preferences VALUES (?, ?)',
      ['computed.sources', '[{"id":"old"}]'],
    );
    await config.savePlacements(false, [
      for (final id in ['curve', 'history', 'mixed', 'goal'])
        WidgetPlacement(id: id, width: PanelWidth.single),
    ]);
    await config.addPin(
      ChartPin(
        definitionId: 'goal',
        period: StatsPeriod.custom,
        chart: ChartKind.line,
        range: (start: day(0), end: day(7)),
      ),
    );
    await old.close();
    for (var pass = 0; pass < 2; pass++) {
      final upgraded = OdinDatabase(NativeDatabase(file));
      try {
        expect(
          (await upgraded.customSelect('PRAGMA integrity_check').getSingle())
              .data
              .values
              .single,
          'ok',
        );
        expect(
          await upgraded.customSelect('PRAGMA foreign_key_check').get(),
          isEmpty,
        );
        final data = await TrackerRepository(upgraded).read();
        expect(data.trackers.map((item) => item.id), [tracker.id]);
        expect(data.value(tracker, day(1)), 4);
        expect(
          await upgraded
              .customSelect(
                "SELECT id FROM tracker_entries WHERE tracker_id = 'retired'",
              )
              .get(),
          isEmpty,
        );
        final migrated = (await GoalRepository(upgraded).read()).single;
        expect(migrated.id, 'goal');
        expect(migrated.title, 'Count target');
        expect(migrated.ring, isTrue);
        expect(migrated.start, day(0));
        expect(migrated.end, day(7));
        final updated = AnalyticsConfig(upgraded);
        final definitions = {
          for (final item in await updated.definitions()) item.id: item,
        };
        expect(definitions.keys.toSet(), {'curve', 'board', 'mixed'});
        expect(definitions['curve']!.runningTotal, isTrue);
        expect(definitions['board']!.view, WidgetView.board);
        expect(definitions['mixed']!.sourceId, source);
        expect((await updated.placements(false)).map((item) => item.id), [
          'curve',
          'mixed',
        ]);
        expect((await updated.pins()).single.definitionId, 'goal');
      } finally {
        await upgraded.close();
      }
    }
  });

  test(
    'running totals use recorded values and semantic overlays keep their roles',
    () async {
      final limit = await create(TrackerKind.limit, limit: 5);
      await trackers.setValue(limit.id, day(0), 0);
      await trackers.setValue(limit.id, day(2), 5);
      await trackers.setValue(limit.id, day(3), 2);
      final source = WidgetSource.tracker(limit);
      final data = await stats(day(4));
      final range = (start: day(0), end: day(4));
      AnalyticsSnapshot chart(bool running, WidgetGrouping group) =>
          widgetSnapshot(
            AnalyticsWidgetDefinition(
              sourceId: source.id,
              view: WidgetView.line,
              measure: WidgetMeasure.average,
              grouping: group,
              runningTotal: running,
              showLimit: true,
              rolling: 7,
            ),
            source,
            data,
            range,
            StatsPeriod.last30,
          );
      final raw = chart(false, WidgetGrouping.auto);
      expect(raw.points.map((point) => point.value), [0, null, 5, 2, null]);
      expect(raw.limitSeriesIndex, 1);
      expect(raw.movingSeriesIndex, 2);
      final cumulative = chart(true, WidgetGrouping.day);
      expect(cumulative.points.map((point) => point.value), [
        0,
        null,
        5,
        7,
        null,
      ]);
      expect(cumulative.series, hasLength(1));
      expect(source.value(data, range, WidgetMeasure.bestStreak), 2);
      for (final accent in [
        const Color(0xff3fb950),
        const Color(0xffb392f0),
        const Color(0xffc7cbd4),
        const Color(0xffe6ad49),
        const Color(0xff53d5e6),
      ]) {
        final values = chartColors(accent, 4, limit: {2}, moving: 3);
        expect(values.toSet(), hasLength(4));
        expect(values[0], accent);
        expect(values[2], chartColors(accent, 2, limit: {1})[1]);
      }
    },
  );

  testWidgets(
    'Goals gallery stays available and Customize omits the standard goal menu',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        OdinApp(
          today: day(3),
          environment: Environment.production,
          tasks: tasks,
          trackers: trackers,
          preferences: {},
          save: (_, _) async {},
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Statistics'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Goal'));
      await tester.pumpAndSettle();
      expect(find.text('Create from scratch'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Create from scratch'),
        findsOneWidget,
      );
      expect(find.text('My goals'), findsNothing);
      expect(find.text('Use a template'), findsOneWidget);
      expect(find.text('General'), findsNothing);
      await tester.tap(find.byTooltip('Close goal gallery'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Customize Statistics'));
      await tester.pumpAndSettle();
      expect(find.text('Add standard goal'), findsNothing);
      expect(find.text('Done'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await goals.read(), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Goals keep platform widths, preserve pin settings and switch archives',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1500, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final tracker = await create(TrackerKind.duration);
      await trackers.setValue(tracker.id, day(3), 180);
      final reached = Goal(
        id: 'reached',
        title: 'Three study hours',
        sourceId: WidgetSource.tracker(tracker).id,
        measure: WidgetMeasure.total,
        target: 180,
        start: day(0),
        end: day(9),
        ring: true,
      );
      final working = reached.update({
        'id': 'working',
        'title': 'Ten study hours',
        'target': 600,
        'ring': false,
        'showPace': true,
      });
      final archived = working.update({
        'id': 'archived',
        'title': 'Previous target',
      });
      await goals.save(reached);
      await goals.save(working, windows: true, todayPin: true);
      await goals.save(archived);
      await goals.archive(archived, await stats(day(3)), day(3));
      final config = AnalyticsConfig(db);
      final pins = await config.pins();
      final linked = await config.placements(true);
      await db.customStatement(
        'INSERT OR REPLACE INTO analytics_preferences VALUES (?, ?)',
        [
          'goals.placements.windows',
          jsonEncode([
            const WidgetPlacement(
              id: 'working',
              width: PanelWidth.single,
              hidden: true,
            ).toJson(),
            const WidgetPlacement(
              id: 'reached',
              width: PanelWidth.wide,
            ).toJson(),
          ]),
        ],
      );
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        OdinApp(
          today: day(3),
          environment: Environment.production,
          tasks: tasks,
          trackers: trackers,
          preferences: const {'accent': 0xffb392f0},
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();
      await tap(find.widgetWithText(ListTile, 'Statistics'));
      final cards = find.byType(GoalCard);
      expect(cards, findsNWidgets(2));
      expect(tester.getSize(cards.first).width, 1200);
      expect(tester.getSize(cards.last).width, 593);
      expect(find.textContaining('Achieved'), findsOneWidget);
      expect(
        tester.widget<Text>(find.textContaining('Achieved')).style?.color,
        OdinPalette.dark.success,
      );
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      expect(find.text('Duration'), findsNothing);
      expect(find.textContaining('Required pace'), findsNothing);
      Finder card(String id) =>
          find.byWidgetPredicate((w) => w is GoalCard && w.goal.id == id);
      final bar = find.descendant(
        of: card('working'),
        matching: find.byType(LinearProgressIndicator),
      );
      final ring = find.descendant(
        of: card('reached'),
        matching: find.byType(CircularProgressIndicator),
      );
      expect(tester.getSize(bar).width, greaterThan(1100));
      final barBounds = tester.getRect(card('working'));
      final ringBounds = tester.getRect(card('reached'));
      expect(barBounds.height, 185);
      expect(ringBounds.height, barBounds.height);
      expect(tester.getSize(ring).width, 112);
      expect(ringBounds.right - tester.getRect(ring).right, 33);
      final menu = find.descendant(
        of: card('reached'),
        matching: find.byTooltip('Manage goal'),
      );

      expect(
        tester.getTopLeft(ring).dy,
        greaterThan(tester.getCenter(menu).dy),
      );
      expect(find.textContaining('Achieved \u00b7 '), findsOneWidget);
      final workingCard = card('working');
      await tap(
        find.descendant(
          of: workingCard,
          matching: find.byTooltip('Manage goal'),
        ),
      );
      expect(find.text('Expand'), findsNothing);
      await tap(find.text('Archive'));
      expect(find.text('This goal is also pinned to Today.'), findsOneWidget);
      expect(find.text('Keep on Today'), findsOneWidget);
      expect(find.text('Remove from Today as well'), findsOneWidget);
      await tap(find.text('Cancel'));
      expect((await goals.placements(true)).map((item) => item.id), [
        'working',
        'reached',
      ]);
      expect(
        (await goals.placements(true)).map((item) => item.width),
        contains(PanelWidth.wide),
      );
      expect(
        (await config.pins()).map((item) => item.toJson()),
        pins.map((item) => item.toJson()),
      );
      expect(
        (await config.placements(true)).map((item) => item.toJson()),
        linked.map((item) => item.toJson()),
      );
      await tap(find.text('Show archived'));
      expect(find.text('Previous target'), findsOneWidget);
      expect(find.text('Three study hours'), findsOneWidget);
      final reachedCard = card('reached');
      await tap(find.byTooltip('Customize Statistics'));
      Future<void> swapGoals(Finder source, Finder target) async {
        await tester.ensureVisible(source);
        await tester.pumpAndSettle();
        final drag = await tester.startGesture(tester.getCenter(source));
        await drag.moveTo(tester.getCenter(target));
        await tester.pumpAndSettle();
        await drag.up();
        await tester.pumpAndSettle();
      }

      await swapGoals(workingCard, reachedCard);
      expect(
        tester.getTopLeft(reachedCard).dy,
        lessThan(tester.getTopLeft(workingCard).dy),
      );
      await tap(find.text('Cancel'));
      expect(
        tester.getTopLeft(workingCard).dy,
        lessThan(tester.getTopLeft(reachedCard).dy),
      );
      expect(find.text('Hide archived'), findsOneWidget);
      await tap(find.text('Hide archived'));
      expect(find.text('Ten study hours'), findsOneWidget);
      await tap(find.byTooltip('Customize Statistics'));
      await swapGoals(workingCard, reachedCard);
      expect(
        tester.getTopLeft(reachedCard).dy,
        lessThan(tester.getTopLeft(workingCard).dy),
      );
      await tap(find.text('Done'));
      expect((await goals.placements(true)).map((item) => item.id), [
        'reached',
        'working',
      ]);
      await tap(find.widgetWithText(ListTile, 'Calendar'));
      await tap(find.widgetWithText(ListTile, 'Statistics'));
      expect(
        tester.getTopLeft(reachedCard).dy,
        lessThan(tester.getTopLeft(workingCard).dy),
      );
      await tap(find.byTooltip('Customize Statistics'));
      final edge = find.byKey(
        const ValueKey(((kind: CardKind.goal, value: 'working'), false)),
      );
      await tester.ensureVisible(edge);
      final point = tester.getCenter(edge);
      final resize = await tester.startGesture(point);
      await resize.moveTo(point.translate(40, 0));
      await tester.pumpAndSettle();
      expect(tester.getSize(workingCard).width, 593);
      expect(
        tester.getTopLeft(workingCard).dy,
        tester.getTopLeft(reachedCard).dy,
      );
      expect(
        tester.getSize(workingCard).height,
        tester.getSize(reachedCard).height,
      );
      await resize.up();
      await tester.pumpAndSettle();
      await tap(find.text('Done'));
      expect(
        (await goals.placements(true)).map((item) => item.width),
        everyElement(PanelWidth.wide),
      );
      await tap(find.widgetWithText(ListTile, 'Calendar'));
      await tap(find.widgetWithText(ListTile, 'Statistics'));
      expect(tester.getSize(workingCard).width, 593);
      await tap(find.byTooltip('Customize Statistics'));
      await tap(find.text('Reset to default'));
      expect(tester.getSize(workingCard).width, 1200);
      await tap(find.text('Undo reset'));
      expect(tester.getSize(workingCard).width, 593);
      await tap(find.text('Cancel'));
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'Goal creation Undo clears its pin and is dismissed on navigation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 870));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await trackers.create(
        TrackerDraft(
          title: 'Study for the goal',
          kind: TrackerKind.duration,
          icon: TrackerIcon.chartLine,
          unit: TrackerUnit.minutes,
          start: day(0),
          target: TrackerDraft.defaultTarget,
        ),
      );
      final tracker = (await trackers.read()).trackers.single;
      await trackers.setValue(tracker.id, day(3), 180);
      final config = AnalyticsConfig(db);
      await tester.pumpWidget(
        OdinApp(
          today: day(3),
          environment: Environment.production,
          tasks: tasks,
          trackers: trackers,
          preferences: {},
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.widgetWithText(ListTile, 'Statistics'));
      Future<void> openGallery() async {
        await tap(find.text('Add'));
        await tap(find.text('Goal'));
        await tap(find.text(tracker.title).hitTestable().first);
      }

      Future<void> enterTarget(String amount) async {
        final target = find.widgetWithText(TextField, 'Target');
        await tester.ensureVisible(target);
        await tester.enterText(target, amount);
        await tester.pumpAndSettle();
      }

      final create = find.widgetWithText(FilledButton, 'Create');
      await openGallery();
      await tap(find.text('Total duration'));
      await tap(find.text('Cancel'));
      expect(find.text('Total duration'), findsOneWidget);
      expect(await goals.read(), isEmpty);

      for (final amount in ['2', '100:15']) {
        await tap(find.text('Total duration'));
        await enterTarget(amount);
        expect(find.text('Pin to Today'), findsNothing);
        await tap(create);
        expect(find.text('Undo'), findsNothing);
        expect(find.text('Total duration'), findsOneWidget);
      }

      expect((await goals.read()).map((goal) => goal.target), [120, 6015]);
      await tap(find.text('Create from scratch'));
      await tap(find.text('Cancel'));
      expect(find.text('Total duration'), findsOneWidget);
      await tap(find.text('Create from scratch'));
      await tap(find.text('Choose a source'));
      await tap(find.text(tracker.title).hitTestable().last);
      await tap(find.text('Set start date'));
      await tap(find.widgetWithText(FilledButton, 'OK'));
      await enterTarget('3');
      await tap(find.widgetWithText(CheckboxListTile, 'Pin to Today'));
      await tap(create);
      expect(find.text('3 goals added'), findsOneWidget);
      expect(await goals.read(), hasLength(3));
      expect(await config.pins(), hasLength(1));
      await tap(find.text('Undo'));
      expect(await goals.read(), isEmpty);
      expect(await config.pins(), isEmpty);
      expect((await trackers.read()).trackers.single.id, tracker.id);

      await openGallery();
      await tap(find.text('Total duration'));
      await enterTarget('2');
      await tap(create);
      await tap(find.text('Done'));
      expect(find.text('1 goal added'), findsOneWidget);
      await tap(find.widgetWithText(ListTile, 'Trackers'));
      expect(find.text('Undo'), findsNothing);
      expect(await goals.read(), hasLength(1));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('Statistics discloses goals independently of the period', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final tracker = await create(TrackerKind.duration);
    await trackers.setValue(tracker.id, day(3), 90);
    for (var index = 0; index < 5; index++) {
      final goal = Goal(
        id: 'list-$index',
        title: 'Study goal $index',
        sourceId: WidgetSource.tracker(tracker).id,
        measure: WidgetMeasure.total,
        target: 600,
        start: day(0),
        end: day(9),
      );
      await goals.save(goal, windows: false, place: true);
      if (index == 4) await goals.archive(goal, await stats(day(3)), day(3));
    }

    await tester.pumpWidget(
      OdinApp(
        today: day(3),
        environment: Environment.production,
        tasks: tasks,
        trackers: trackers,
        preferences: {},
        save: db.save,
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    expect(find.byType(NavigationDestination), findsNWidgets(4));
    await tap(find.text('Statistics'));
    final period = find.byKey(const ValueKey('Statistics period'));
    expect(
      tester.getTopLeft(find.text('Goals')).dy,
      lessThan(tester.getTopLeft(period).dy),
    );
    expect(find.byType(GoalCard), findsNWidgets(3));
    await tap(find.byTooltip('Settings'));
    await tap(find.byTooltip('Back to Statistics'));
    expect(find.byType(GoalCard), findsNWidgets(3));
    await tap(find.text('Show more (1)'));
    expect(find.byType(GoalCard), findsNWidgets(4));
    await tap(find.text('Show archived'));
    expect(find.byType(GoalCard), findsNWidgets(5));
    await tap(find.byTooltip('Previous period'));
    expect(find.byType(GoalCard), findsNWidgets(5));
    expect(find.text('15%'), findsNWidgets(5));
    await tap(find.text('Hide archived'));
    expect(find.byType(GoalCard), findsNWidgets(4));
    await tap(find.text('Show less'));
    expect(find.byType(GoalCard), findsNWidgets(3));
    await tap(find.byTooltip('Customize Statistics'));
    expect(find.byType(GoalCard), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('All goal templates share validation and real previews', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(393, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final sources = <WidgetSource>[
      for (final general in GeneralSource.values) WidgetSource.general(general),
      for (final kind in TrackerKind.values)
        WidgetSource.tracker(
          await create(
            kind,
            target: kind == TrackerKind.weekly ? 2 : null,
            limit: kind.threshold ? 5 : null,
          ),
        ),
    ];
    final snapshot = await stats(day(3));
    final variants = [
      for (final source in sources)
        for (final template in goalTemplates(source)) (source, template),
    ];
    expect(variants, hasLength(24));

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    for (final (source, template) in variants) {
      GoalEdit? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: obsidian(const Color(0xff53d5e6), false),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await editGoal(
                    context,
                    snapshot,
                    source: source,
                    measure: template.measure,
                  );
                },
                child: const Text('Open template'),
              ),
            ),
          ),
        ),
      );
      await tap(find.text('Open template'));
      expect(find.text('Goal title (optional)'), findsOneWidget);
      expect(find.text('What to track'), findsNothing);
      expect(find.text('Calculate'), findsNothing);
      expect(find.text('Pin to Today'), findsNothing);
      expect(find.textContaining('Start · '), findsOneWidget);
      expect(find.text('Set end date (optional)'), findsOneWidget);
      final allowsUpper = goalAllowsUpper(source, template.measure);
      expect(
        find.text('Target condition'),
        allowsUpper ? findsOneWidget : findsNothing,
      );
      final duration = source.isDuration(template.measure);
      final target = find.widgetWithText(TextField, 'Target');
      expect(tester.widget<TextField>(target).controller?.text, isEmpty);
      final unit = duration ? 'hours' : source.unit(template.measure);
      expect(
        tester.widget<TextField>(target).decoration!.suffixText,
        unit.isEmpty ? null : unit,
      );
      final submit = find.widgetWithText(FilledButton, 'Create');
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);

      final maintenance =
          !template.measure.streak &&
          (!const [
                WidgetMeasure.total,
                WidgetMeasure.positive,
                WidgetMeasure.individualCompletions,
              ].contains(template.measure) ||
              (source.tracker?.kind == TrackerKind.limit && allowsUpper));
      expect(
        find.text('Calendar period'),
        maintenance ? findsOneWidget : findsNothing,
      );
      await tester.ensureVisible(target);
      await tester.enterText(target, '2');
      await tester.pumpAndSettle();
      expect(find.byType(GoalCard), findsNothing);
      await tap(find.text('Live preview'));
      final preview = tester.widget<GoalCard>(find.byType(GoalCard));
      expect(preview.previewOutline, const Color(0xff53d5e6));
      expect(preview.goal.evaluate(snapshot).title, contains(source.title));
      expect(preview.goal.ring, isFalse);
      await tap(find.text('Progress ring'));
      expect(tester.widget<GoalCard>(find.byType(GoalCard)).goal.ring, isTrue);
      await tap(submit);
      expect(result?.goal.title, isEmpty);
      expect(result?.goal.sourceId, source.id);
      expect(result?.goal.measure, template.measure);
      expect(result?.goal.target, duration ? 120 : 2);
      expect(result?.goal.start, snapshot.today);
      expect(result?.goal.end, isNull);
      expect(result?.goal.ring, isTrue);
    }
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets(
    'An existing goal can clear its deadline and preview a ring without data',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final tracker = await create(TrackerKind.minimum, limit: 5);
      final snapshot = await stats(day(3));
      final goal = Goal(
        sourceId: WidgetSource.tracker(tracker).id,
        measure: WidgetMeasure.average,
        target: 5,
        start: day(0),
        end: day(9),
        ring: true,
        title: 'A long title for a recurring Minimum goal',
      );
      GoalEdit? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    result = await editGoal(context, snapshot, existing: goal),
                child: const Text('Edit deadline'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Edit deadline'));
      await tester.pumpAndSettle();
      final clear = find.byTooltip('Clear end date');
      await tester.ensureVisible(clear);
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(find.text('Set end date (optional)'), findsOneWidget);
      expect(find.text('Calendar period'), findsOneWidget);
      await tester.tap(find.text('Live preview'));
      await tester.pumpAndSettle();
      final ring = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      );
      expect(ring.value, 0);
      expect(
        find.bySemanticsLabel('Goal progress unavailable'),
        findsOneWidget,
      );
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(result?.goal.end, isNull);
      expect(result?.goal.maintenance, isTrue);
      expect(result?.goal.evaluate(snapshot).value, isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('One goal has the same Bar and Ring geometry at each width', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1500, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final tracker = await create(TrackerKind.duration);
    await trackers.setValue(tracker.id, day(3), 195);
    final snapshot = await stats(day(3));
    final goal = Goal(
      id: 'geometry',
      title: 'Study with a longer title at narrow widths',
      sourceId: WidgetSource.tracker(tracker).id,
      measure: WidgetMeasure.total,
      target: 150,
      start: day(0),
      end: day(9),
      upper: true,
    );
    for (final scale in [1.0, 1.3]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      for (final width in [343.0, 360.0, 393.0, 411.0, 600.0, 1200.0]) {
        Future<Rect> render(bool ring) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: obsidian(const Color(0xff53d5e6), false),
              home: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: width,
                  child: GoalCard(
                    goal.update({'ring': ring}),
                    snapshot,
                    actions: IconButton(
                      tooltip: 'Goal menu',
                      onPressed: () {},
                      icon: const Icon(Icons.more_vert),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          return tester.getRect(find.byType(GoalCard));
        }

        final bar = await render(false);
        final ring = await render(true);
        expect(ring, bar, reason: '$width px at scale $scale');
        expect(find.text('130% used'), findsOneWidget);
        final indicator = find.byType(CircularProgressIndicator);
        expect(indicator, findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        final circle = tester.getRect(indicator);
        if (width >= 1200 && scale == 1) {
          expect(circle.width, 112, reason: '$width px');
          expect(ring.right - circle.right, 33);
        } else {
          expect(circle.width, inInclusiveRange(32, 112));
          expect(ring.right - circle.right, inInclusiveRange(18, 33));
        }
        expect(
          find.bySemanticsLabel('Goal progress, 130% used'),
          findsOneWidget,
        );
        final menu = tester.getRect(find.byTooltip('Goal menu'));
        expect(circle.top, greaterThanOrEqualTo(menu.center.dy));

        expect(circle.right, lessThan(ring.right));
        expect(circle.bottom, lessThan(ring.bottom));
      }
    }
  });

  testWidgets('Statistics fits on the navigation bar at 343 px and 130% text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(343, 800));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      OdinApp(
        today: day(3),
        environment: Environment.production,
        tasks: tasks,
        trackers: trackers,
        preferences: {},
        save: (_, _) async {},
      ),
    );
    await tester.pumpAndSettle();
    final bar = find.byType(NavigationBar);
    Finder label(String label) =>
        find.descendant(of: bar, matching: find.text(label));
    expect(
      tester.getSize(label('Statistics')).height,
      lessThanOrEqualTo(tester.getSize(label('Trackers')).height),
    );
    expect(tester.getSize(bar).height, 64);
    for (final safeArea in [24.0, 48.0]) {
      tester.view.padding = FakeViewPadding(
        bottom: safeArea * tester.view.devicePixelRatio,
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(bar).height, 64 + safeArea);
      expect(
        tester.getBottomLeft(label('Statistics')).dy,
        lessThanOrEqualTo(tester.getRect(bar).bottom - safeArea),
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Duration goals accept hours and minutes without rounding storage',
    (tester) async {
      final tracker = await create(TrackerKind.duration);
      final snapshot = await stats(day(3));
      GoalEdit? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await editGoal(
                    context,
                    snapshot,
                    source: WidgetSource.tracker(tracker),
                    measure: WidgetMeasure.total,
                  );
                },
                child: const Text('Open goal editor'),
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

      await tap(find.text('Open goal editor'));
      final target = find.widgetWithText(TextField, 'Target');
      await tester.ensureVisible(target);
      await tester.enterText(target, '2:75');
      await tester.pumpAndSettle();
      final submit = find.widgetWithText(FilledButton, 'Create');
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.enterText(target, '2:15');
      await tester.pumpAndSettle();
      await tap(submit);
      expect(result?.goal.target, 135);
      expect(result?.goal.start, day(3));
      expect(result?.goal.end, isNull);
    },
  );
}
