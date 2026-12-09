import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/insights/analytics_config.dart';
import 'package:odin/features/insights/charts.dart';
import 'package:odin/features/insights/statistics.dart';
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
  testWidgets(
    'Legacy standard offers a one-time choice and Reset persists the platform standard',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 650));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final folder = Directory.systemTemp.createTempSync('odin-layout-');
      addTearDown(() => folder.delete(recursive: true));
      final file = File('${folder.path}/odin.sqlite');
      var db = OdinDatabase(NativeDatabase(file));
      addTearDown(() => db.close());
      final old = [
        for (final panel in DashboardPanel.values)
          {'panel': panel.name, 'width': PanelWidth.single.name},
      ];
      await db.customStatement(
        'INSERT INTO dashboard_layout (slot, panels) VALUES (1, ?)',
        [jsonEncode(old)],
      );
      final pin = ChartPin(period: StatsPeriod.week, chart: ChartKind.line);
      await AnalyticsConfig(db).addPin(pin);
      Future<void> restart() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        await db.close();
        db = OdinDatabase(NativeDatabase(file));
        await openApp(tester, db);
      }

      final standardRow = find.byKey(
        const ValueKey('Windows first dashboard row'),
      );
      await openApp(tester, db);
      expect(find.text('Use new default'), findsOneWidget);
      expect(standardRow, findsNothing);
      await tap(tester, find.text('Keep current layout'));
      await restart();
      expect(find.text('Use new default'), findsNothing);
      expect(standardRow, findsNothing);
      expect(await DashboardLayout.load(db), hasLength(old.length));

      await tap(tester, find.byTooltip('Customize dashboard'));
      await tap(tester, find.text('Reset to default'));
      await tap(tester, find.text('Done'));
      await restart();
      expect(standardRow, findsOneWidget);
      expect((await DashboardLayout.read(db, windows: true)).standard, isTrue);
      expect(await DashboardLayout.load(db), DashboardLayout.defaults());
      expect((await AnalyticsConfig(db).pins()).single.toJson(), pin.toJson());

      await db.customStatement(
        'UPDATE dashboard_layout SET panels = ? WHERE slot = 1',
        [jsonEncode(old)],
      );
      await restart();
      await tap(tester, find.text('Use new default'));
      await restart();
      expect(standardRow, findsOneWidget);
      expect(find.text('Use new default'), findsNothing);

      old.first['width'] = PanelWidth.wide.name;
      await db.customStatement(
        'UPDATE dashboard_layout SET panels = ? WHERE slot = 1',
        [jsonEncode(old)],
      );
      await restart();
      expect(find.text('Use new default'), findsNothing);
      expect(standardRow, findsNothing);
      expect((await DashboardLayout.load(db)).first.width, PanelWidth.wide);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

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
      expect(find.text('Task 1'), findsNothing);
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
      final summary = tile(DashboardPanel.summary);
      expect(tester.getSize(summary).width, 230);
      expect(tester.getSize(board).height, tester.getSize(summary).height);
      expect(find.text('1 / 6 tasks'), findsOneWidget);
      expect(find.text('1 / 7 tasks'), findsOneWidget);
      final bars = find.descendant(
        of: summary,
        matching: find.byType(LinearProgressIndicator),
      );
      expect(
        tester
            .widgetList<LinearProgressIndicator>(bars)
            .map((bar) => bar.value),
        [1 / 6, 1 / 7],
      );
      expect(
        tester.getRect(board).right,
        lessThan(tester.getRect(summary).left),
      );
      expect(
        tester.getSize(board).width,
        greaterThan(tester.getSize(summary).width),
      );
      expect(
        tester.getTopLeft(tile(DashboardPanel.tasks)).dy,
        tester.getTopLeft(tile(DashboardPanel.trackers)).dy,
      );
      final tasksFooter = find.text('Show all tasks');
      final trackersFooter = find.text('Show all trackers');
      expect(
        tester.getCenter(tasksFooter).dy,
        tester.getCenter(trackersFooter).dy,
      );
      await tap(tester, tasksFooter);
      expect(
        tester.getCenter(find.text('Show less')).dy,
        tester.getCenter(trackersFooter).dy,
      );
      await tap(tester, find.text('Show less'));
      final newest = find.byKey(ValueKey(today));
      final size = tester.getSize(newest);
      expect(size.width, size.height);

      await tester.binding.setSurfaceSize(const Size(1590, 850));
      await tester.pumpAndSettle();
      expect(cells().evaluate().length, greaterThan(narrowCount));
      expect(tester.getSize(summary).width, 230);
      expect(tester.getSize(board).height, tester.getSize(summary).height);
      expect(tester.getSize(newest), size);
      expect(
        tester.getRect(board).right,
        lessThan(tester.getRect(summary).left),
      );
      expect(
        tester.getRect(newest).right,
        lessThan(tester.getRect(summary).left),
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
      await openApp(tester, db);

      final summary = tile(DashboardPanel.summary);
      Finder inside(Finder matching) =>
          find.descendant(of: summary, matching: matching);
      expect(inside(find.text('N/A')), findsNWidgets(2));
      expect(inside(find.text('0 / 0 tasks')), findsNWidgets(2));
      expect(inside(find.byType(LinearProgressIndicator)), findsNothing);
      expect(
        tester.getSize(summary).height,
        tester.getSize(tile(DashboardPanel.activity)).height,
      );
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  test('Platform defaults differ without replacing a saved layout', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    expect((await DashboardLayout.load(db)).map((tile) => tile.panel), [
      DashboardPanel.summary,
      DashboardPanel.activity,
      DashboardPanel.tasks,
      DashboardPanel.trackers,
    ]);
    expect(
      (await DashboardLayout.load(db, windows: true)).map((tile) => tile.panel),
      [
        DashboardPanel.activity,
        DashboardPanel.summary,
        DashboardPanel.tasks,
        DashboardPanel.trackers,
      ],
    );
    final existing = [
      (panel: DashboardPanel.weeklyReview, width: PanelWidth.full),
    ];
    await DashboardLayout.save(db, existing);
    expect(await DashboardLayout.load(db), existing);
    expect(await DashboardLayout.load(db, windows: true), existing);
  });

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
      await tap(tester, find.text('Show all tasks'));
      expect(find.text('Finished earlier'), findsOneWidget);
      expect(find.text('Open item 5'), findsOneWidget);
      await tap(tester, find.text('Show less'));
      expect(find.text('Open item 5'), findsNothing);
      await tap(tester, find.text('Show all trackers'));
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
      await tap(tester, find.text('Show all tasks'));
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
      await tap(tester, find.byTooltip('Customize Tasks'));
      await tap(tester, find.text('Two columns'));
      expect(tester.getSize(tasks).width, greaterThan(originalWidth * 2));
      await tap(tester, find.byTooltip('Customize Activity board'));
      await tap(tester, find.text('Hide panel'));
      expect(tile(DashboardPanel.activity), findsNothing);
      await tap(tester, find.text('Add panel'));
      await tap(tester, find.text('Activity board').last);
      expect(tile(DashboardPanel.activity), findsOneWidget);
      final dragHandle = find.byTooltip('Drag Activity board to reorder');
      await tester.ensureVisible(dragHandle);
      await tester.pumpAndSettle();
      final start = tester.getCenter(dragHandle);
      final destination = tester.getCenter(tile(DashboardPanel.weeklyReview));
      await tester.dragFrom(start, destination - start);
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('Customize Daily review'));
      await tap(tester, find.text('Hide panel'));
      await tap(tester, find.text('Done'));
      final order = (await DashboardLayout.load(db))
          .map((tile) => tile.panel)
          .toList();
      expect(
        order.indexOf(DashboardPanel.activity),
        lessThan(order.indexOf(DashboardPanel.weeklyReview)),
      );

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
