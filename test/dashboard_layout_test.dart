import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/goals/goal.dart';
import 'package:odin/features/goals/goal_repository.dart';
import 'package:odin/features/insights/analytics_config.dart';
import 'package:odin/features/insights/analytics_widget.dart';
import 'package:odin/features/reviews/review_repository.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/today/dashboard_layout.dart';
import 'package:odin/features/today/dashboard.dart';
import 'package:odin/features/trackers/tracker_card.dart';
import 'package:odin/features/trackers/tracker_icon_picker.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

class _VersionFive extends OdinDatabase {
  _VersionFive(super.executor);

  @override
  int get schemaVersion => 5;
}

final today = DateTime(2026, 12, 8);

Future<void> openApp(WidgetTester tester, OdinDatabase db) async {
  await tester.pumpWidget(
    OdinApp(
      today: today,
      environment: Environment.production,
      tasks: TaskRepository(db),
      trackers: TrackerRepository(db, clock: () => today),
      preferences: await db.preferences(),
      save: db.save,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder tile(DashboardPanel panel) => find.byKey(ValueKey(panel));

void main() {
  testWidgets('Today Reset clears only the current platform pins after Done', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.customStatement(
      'INSERT INTO dashboard_layout (slot, panels) VALUES (1, ?)',
      [
        jsonEncode({
          'tiles': [
            {'panel': 'summary', 'width': 'full'},
            {'panel': 'weeklyReview', 'width': 'full'},
          ],
        }),
      ],
    );
    final config = AnalyticsConfig(db);
    final definition = AnalyticsWidgetDefinition(
      id: 'pinned-widget',
      sourceId: GeneralSource.tasks.id,
      view: WidgetView.metric,
      measure: WidgetMeasure.total,
      title: 'Pinned widget',
    );
    final android = ChartPin.forWidget(definition, false);
    await config.saveWidget(definition, placeOnWindows: true, pin: android);
    await config.setTodayPin(definition, true, pinned: true);
    final goals = GoalRepository(db);
    final goal = Goal(
      id: 'pinned-goal',
      sourceId: GeneralSource.tasks.id,
      start: today,
      measure: WidgetMeasure.total,
      target: 20,
      title: 'Pinned goal',
    );
    await goals.save(goal, windows: true, todayPin: true, place: true);
    final original = (await config.pins()).map((pin) => pin.toJson()).toList();

    await openApp(tester, db);
    expect(tile(DashboardPanel.summary), findsOneWidget);
    expect(find.text('Weekly planning'), findsNothing);
    final stored = await db
        .customSelect('SELECT panels FROM dashboard_layout')
        .getSingle();
    expect(stored.read<String>('panels'), isNot(contains('weeklyReview')));
    await tap(tester, find.byTooltip('Customize dashboard'));
    await tap(tester, find.byTooltip('Customize pinned panel').first);
    expect(find.text('Hide panel'), findsNothing);
    await tap(tester, find.text('Unpin'));
    await tap(tester, find.text('Reset to default'));
    expect(find.text('Pinned goal'), findsNothing);
    expect((await config.pins()).map((pin) => pin.toJson()), original);
    await tap(tester, find.text('Cancel'));
    expect((await config.pins()).map((pin) => pin.toJson()), original);
    await tap(tester, find.byTooltip('Customize dashboard'));
    await tap(tester, find.text('Reset to default'));
    await tap(tester, find.text('Done'));
    expect(find.text("Today's tasks"), findsOneWidget);
    expect(tile(DashboardPanel.summary), findsNothing);
    expect((await DashboardLayout.read(db, windows: true)).standard, isTrue);
    expect(await DashboardLayout.load(db), DashboardLayout.defaults());
    expect((await config.pins()).single.toJson(), android.toJson());
    expect((await config.definitions()).single.id, definition.id);
    expect((await goals.read()).single.id, goal.id);
    await tap(tester, find.byTooltip('Customize dashboard'));
    await tap(tester, find.text('Add standard panel'));
    expect(find.text('Weekly planning'), findsNothing);
    await tap(tester, find.text('Task completion').last);
    await tap(tester, find.text('Cancel'));
    expect(tile(DashboardPanel.summary), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
    'Windows defaults give the board room and grow historical weeks to the left',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 650));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db);
      final tasks = TaskRepository(db);
      await tasks.add(today, [
        for (var i = 1; i < 7; i++) TaskDraft('Task $i'),
      ]);
      await tasks.complete((await tasks.read()).on(today).first, true);
      await tasks.add(DateTime(2026, 12, 1), [const TaskDraft('Earlier task')]);
      await tasks.add(DateTime(2026, 12, 9), [const TaskDraft('Future task')]);
      for (var i = 1; i < 7; i++) {
        await repo.create(
          TrackerDraft(
            title: 'Tracker $i',
            kind: TrackerKind.numeric,
            icon: TrackerIcon.water,
            unit: TrackerUnit.unitless,
            start: today,
          ),
        );
      }
      await openApp(tester, db);
      expect(find.text('Task 6'), findsOneWidget);
      expect(find.text('Task 1'), findsOneWidget);
      expect(find.text('Tracker 5'), findsOneWidget);
      expect(find.text('Tracker 6'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is TrackerGlyph && w.icon == TrackerIcon.water,
        ),
        findsNWidgets(5),
      );

      Finder cells() => find.descendant(
        of: find.byType(ActivityBoard),
        matching: find.byWidgetPredicate(
          (w) => w is SizedBox && w.key is ValueKey<DateTime>,
        ),
      );
      final narrowCount = cells().evaluate().length;
      final board = tile(DashboardPanel.activity);
      expect(tile(DashboardPanel.summary), findsNothing);
      expect(tester.getSize(board).width, 768);
      expect(
        tester.getTopLeft(tile(DashboardPanel.tasks)).dy,
        tester.getTopLeft(tile(DashboardPanel.trackers)).dy,
      );
      expect(find.byKey(const ValueKey(('tasks', false))), findsNothing);
      final trackersFooter = find.byKey(const ValueKey(('trackers', false)));
      expect(find.text('1 more'), findsOneWidget);
      await tap(tester, trackersFooter);
      expect(find.text('Tracker 6'), findsOneWidget);
      await tap(tester, find.text('Show less'));
      final newest = find.byKey(ValueKey(today));
      final size = tester.getSize(newest);
      expect(size.width, size.height);

      await tester.binding.setSurfaceSize(const Size(1590, 850));
      await tester.pumpAndSettle();
      expect(cells().evaluate().length, greaterThan(narrowCount));
      expect(tester.getSize(board).width, 1200);
      expect(tester.getSize(newest), size);
      expect(
        tester.getRect(newest).right,
        lessThan(tester.getRect(board).right),
      );
      expect(find.byType(TrackerCard), findsNWidgets(5));
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'Windows summary shows N/A and empty tracks when the plan is empty',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 650));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await DashboardLayout.save(db, [
        (panel: DashboardPanel.summary, width: PanelWidth.full),
      ]);
      await openApp(tester, db);

      final summary = tile(DashboardPanel.summary);
      Finder inside(Finder matching) =>
          find.descendant(of: summary, matching: matching);
      expect(inside(find.text('N/A')), findsNWidgets(2));
      expect(inside(find.text('0 / 0 tasks')), findsNWidgets(2));
      expect(inside(find.byType(LinearProgressIndicator)), findsNothing);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  test(
    'Today defaults omit Task completion without replacing saved layouts',
    () async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      expect((await DashboardLayout.load(db)).map((tile) => tile.panel), [
        DashboardPanel.activity,
        DashboardPanel.tasks,
        DashboardPanel.trackers,
      ]);
      expect(
        await DashboardLayout.load(db, windows: true),
        DashboardLayout.defaults(),
      );
      final existing = [
        (panel: DashboardPanel.weeklyReport, width: PanelWidth.full),
      ];
      await DashboardLayout.save(db, existing);
      expect(await DashboardLayout.load(db), existing);
      expect(await DashboardLayout.load(db, windows: true), existing);
    },
  );

  testWidgets(
    'Today limits tasks and trackers and sends task management to Calendar',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 650));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final tasks = TaskRepository(db);
      final trackers = TrackerRepository(db);
      await tasks.add(today, [
        const TaskDraft('Finished earlier'),
        for (var i = 1; i <= 5; i++) TaskDraft('Open item $i'),
      ]);
      await tasks.complete((await tasks.read()).on(today).first, true);
      for (var i = 1; i <= 5; i++) {
        await trackers.create(
          TrackerDraft(
            title: 'Habit $i',
            kind: TrackerKind.daily,
            icon: TrackerIcon.check,
            unit: TrackerUnit.unitless,
            start: today,
          ),
        );
      }
      await openApp(tester, db);
      expect(find.text('Add task'), findsNothing);
      expect(find.text('Finished earlier'), findsNothing);
      expect(find.text('Open item 3'), findsOneWidget);
      expect(find.text('Open item 4'), findsNothing);
      expect(find.text('Habit 2'), findsOneWidget);
      expect(find.text('Habit 3'), findsOneWidget);
      expect(find.text('Habit 4'), findsNothing);
      final compactHeight = tester
          .getSize(tile(DashboardPanel.trackers))
          .height;
      await tap(tester, find.byKey(const ValueKey(('tasks', false))));
      expect(find.text('Finished earlier'), findsOneWidget);
      expect(find.text('Open item 5'), findsOneWidget);
      await tap(tester, find.text('Show less'));
      expect(find.text('Open item 5'), findsNothing);
      await tap(tester, find.byKey(const ValueKey(('trackers', false))));
      expect(find.text('Habit 5'), findsOneWidget);
      expect(
        tester.getSize(tile(DashboardPanel.trackers)).height,
        greaterThan(compactHeight),
      );
      await tap(tester, find.text('Show less'));
      expect(find.text('Habit 5'), findsNothing);

      await tap(tester, find.byTooltip('Add task'));
      expect(find.byType(TextFormField), findsOneWidget);
      expect(find.text('Quick add'), findsNothing);
      await tap(tester, find.text('Cancel'));
      await tap(tester, find.widgetWithText(ListTile, 'Calendar'));
      expect(find.text('Open item 5'), findsNothing);
      expect(find.byTooltip('Add task'), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey(('tasks', false))));
      expect(find.text('Open item 5'), findsOneWidget);
      expect(find.byTooltip('Select tasks'), findsNothing);
    },
  );

  testWidgets(
    'Customize dashboard saves order, widths and hidden panels across resize and restart',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1900, 1200);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await ReviewRepository(
        db,
        clock: () => today,
      ).setMode(ReviewKind.daily, true);
      await ReviewRepository(
        db,
        clock: () => today,
      ).setMode(ReviewKind.weekly, true);
      await DashboardLayout.save(db, [
        for (final panel in DashboardPanel.values)
          (panel: panel, width: PanelWidth.single),
      ]);
      await openApp(tester, db);

      final summary = tile(DashboardPanel.summary);
      final tasks = tile(DashboardPanel.tasks);
      expect(tester.getRect(tasks).top, tester.getRect(summary).top);
      final originalWidth = tester.getSize(tasks).width;
      await tap(tester, find.byTooltip('Customize dashboard'));
      await tap(tester, find.byTooltip('Move Today’s trackers earlier'));
      await tap(tester, find.byTooltip("Customize Today's tasks"));
      await tap(tester, find.text('Two columns'));
      expect(tester.getSize(tasks).width, greaterThan(originalWidth * 2));
      await tap(tester, find.byTooltip('Customize Activity board'));
      await tap(tester, find.text('Hide panel'));
      expect(tile(DashboardPanel.activity), findsNothing);
      await tap(tester, find.text('Add standard panel'));
      await tap(tester, find.text('Activity board').last);
      expect(tile(DashboardPanel.activity), findsOneWidget);
      final dragHandle = find.byTooltip('Drag Activity board to reorder');
      await tester.ensureVisible(dragHandle);
      await tester.pumpAndSettle();
      final start = tester.getCenter(dragHandle);
      final destination = tester.getCenter(tile(DashboardPanel.weeklyReport));
      await tester.dragFrom(start, destination - start);
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('Customize Daily review'));
      await tap(tester, find.text('Hide panel'));
      await tap(tester, find.text('Done'));
      final order = (await DashboardLayout.load(db))
          .map((tile) => tile.panel)
          .toList();
      expect(order.indexOf(DashboardPanel.activity), lessThan(order.length));

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await openApp(tester, db);
      expect(tester.getSize(tasks).width, greaterThan(originalWidth * 2));
      expect(
        tester.getRect(tasks).left,
        greaterThan(tester.getRect(tile(DashboardPanel.trackers)).left),
      );
      expect(tile(DashboardPanel.dailyReview), findsNothing);

      for (final dpr in [1.25, 1.5]) {
        tester.view.devicePixelRatio = dpr;
        tester.view.physicalSize = const Size(984, 611) * dpr;
        await tester.pumpAndSettle();
        expect(tester.getSize(tasks).width, greaterThan(730));
        expect(tester.takeException(), isNull);
      }
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(tester.getSize(tasks).width, tester.getSize(summary).width);
      expect(
        tester.getRect(tasks).top,
        greaterThan(tester.getRect(tile(DashboardPanel.trackers)).bottom),
      );
      tester.view.physicalSize = const Size(1900, 1200);
      await tester.pumpAndSettle();
      expect(tester.getSize(tasks).width, greaterThan(originalWidth * 2));

      await tap(tester, find.byTooltip('Customize dashboard'));
      await tap(tester, find.text('Reset to default'));
      await tap(tester, find.text('Cancel'));
      expect(tile(DashboardPanel.dailyReview), findsNothing);
      await tap(tester, find.byTooltip('Customize dashboard'));
      await tap(tester, find.text('Reset to default'));
      await tap(tester, find.text('Done'));
      expect(tile(DashboardPanel.dailyReview), findsNothing);
      expect(await DashboardLayout.load(db), DashboardLayout.defaults());
      expect(tester.takeException(), isNull);
    },
  );

  test('v5 upgrade preserves preferences and task facts and supports an empty layout', () async {
    final folder = await Directory.systemTemp.createTemp('odin-dashboard-');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/odin.sqlite');
    final old = _VersionFive(NativeDatabase(file));
    await old.save('date_format', 3);
    await TaskRepository(old).add(today, [const TaskDraft('Existing task')]);
    await old.close();

    final db = OdinDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await DashboardLayout.load(db), DashboardLayout.defaults());
    expect((await db.preferences())['date_format'], 3);
    expect(
      (await TaskRepository(db).read()).on(today).single.title,
      'Existing task',
    );
    await DashboardLayout.save(db, []);
    expect(await DashboardLayout.load(db), isEmpty);
    expect(
      await db.customSelect('SELECT id FROM sync_outbox').get(),
      hasLength(1),
    );
  });
}
