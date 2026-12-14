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
import 'package:odin/features/insights/statistics.dart';
import 'package:odin/features/reviews/review_repository.dart';
import 'package:odin/features/reviews/review_workspace.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/today/dashboard_layout.dart';
import 'package:odin/features/trackers/habit_progress.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

DateTime day(int day, [int hour = 0]) => DateTime(2026, 12, day, hour);

Future<Tracker> create(
  TrackerRepository repo,
  TrackerKind kind,
  String title,
) async {
  await repo.create(
    TrackerDraft(
      title: title,
      kind: kind,
      icon: TrackerIcon.star,
      unit: kind.units.first,
      start: day(1),
      limit: kind == TrackerKind.limit ? 5 : null,
    ),
  );
  return (await repo.read()).trackers.singleWhere(
    (tracker) => tracker.title == title,
  );
}

Future<Statistics> stats(
  OdinDatabase db,
  TrackerRepository repo,
  DateTime now,
) async => Statistics(
  await ReviewWorkspace(TaskRepository(db), repo, ReviewRepository(db)).read(),
  now,
);

Goal goalFor(Tracker tracker, String id, {double target = 20}) => Goal(
  id: id,
  sourceId: 'tracker:${tracker.id}',
  measure: WidgetMeasure.total,
  start: day(1),
  target: target,
  title: id,
);

void main() {
  testWidgets(
    'Tracker Customize defers confirmed removal and preserves history on Cancel',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => day(5));
      final used = await create(repo, TrackerKind.counter, 'Read pages');
      await repo.setValue(used.id, day(2), 7);
      await tester.pumpWidget(
        OdinApp(
          today: day(5),
          environment: Environment.production,
          tasks: TaskRepository(db),
          trackers: repo,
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

      await tap(find.byType(NavigationDestination).at(2));
      await tap(find.byTooltip('Customize Trackers'));
      await tap(find.byTooltip('Archive or delete'));
      await tap(find.text('Delete'));
      expect(find.textContaining('1 historical entry'), findsOneWidget);
      await tap(find.widgetWithText(FilledButton, 'Delete'));
      expect(find.text('Read pages'), findsNothing);
      expect((await repo.read()).entry(used, day(2))?.value, 7);
      await tap(find.text('Cancel'));
      expect(find.text('Read pages'), findsOneWidget);
      await tap(find.byTooltip('Customize Trackers'));
      await tap(find.byTooltip('Archive or delete'));
      await tap(find.text('Archive'));
      await tap(find.text('Done'));
      final archived = await repo.read();
      expect(archived.trackers.single.archived, day(5));
      expect(archived.entry(used, day(2))?.value, 7);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  test(
    'Tracker use distinguishes zero, deleted values, habits and midnight',
    () async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => day(5));
      for (final (kind, empty, meaningful) in <(TrackerKind, Object?, Object)>[
        (TrackerKind.counter, 0, 3),
        (TrackerKind.numeric, 0, -2.5),
        (TrackerKind.duration, 0, 8),
        (TrackerKind.limit, 0, 7),
        (TrackerKind.rating, null, 1),
        (TrackerKind.daily, false, true),
        (TrackerKind.weekly, false, true),
        (TrackerKind.time, null, 0),
      ]) {
        final tracker = await create(repo, kind, kind.label);
        expect((await repo.read()).wasUsed(tracker), isFalse);
        await repo.setValue(tracker.id, day(4), empty);
        expect(
          (await repo.read()).wasUsed(tracker),
          kind == TrackerKind.duration,
        );
        await repo.setValue(tracker.id, day(2), meaningful);
        expect((await repo.read()).wasUsed(tracker), isTrue);
        expect(await repo.delete(tracker.id, archived: false), isFalse);
        await repo.setValue(tracker.id, day(2), null);
        if (kind == TrackerKind.duration) {
          await repo.setValue(tracker.id, day(4), null);
        }
        expect(await repo.delete(tracker.id, archived: false), isTrue);
      }
      expect(await db.customSelect('SELECT * FROM trackers').get(), isEmpty);
      expect(
        await db.customSelect('SELECT * FROM tracker_entries').get(),
        isEmpty,
      );
      expect(
        await db.customSelect('SELECT * FROM tracker_goal_versions').get(),
        isEmpty,
      );
      expect(
        await db.customSelect('SELECT * FROM tracker_events').get(),
        isEmpty,
      );
      expect(await db.customSelect('SELECT * FROM sync_outbox').get(), isEmpty);
    },
  );

  test('Confirmed active tracker deletion rechecks history, timers and dependencies', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TrackerRepository(db, clock: () => day(5));
    final config = AnalyticsConfig(db);
    final goals = GoalRepository(db);
    final used = await create(repo, TrackerKind.duration, 'Used duration');
    final retained = await create(repo, TrackerKind.counter, 'Another tracker');
    await repo.setValue(used.id, day(2), 5);
    await repo.setValue(retained.id, day(2), 12);
    final item = AnalyticsWidgetDefinition(
      id: 'linked',
      title: 'Linked history',
      sourceId: 'tracker:${used.id}',
      view: WidgetView.metric,
      measure: WidgetMeasure.total,
    );
    await config.saveWidget(
      item,
      placeOnWindows: true,
      pin: ChartPin.forWidget(item, true),
    );
    await goals.save(
      goalFor(used, 'duration-goal'),
      windows: true,
      todayPin: true,
      place: true,
    );
    final first = await repo.deletionConsequences(used);
    expect(first, contains('1 historical entry will be deleted.'));
    expect(first.join(' '), contains('Linked history (pinned on Today)'));
    final archived = (await repo.archive(used.id))!;
    expect((await repo.read()).entry(used, day(2))?.value, 5);
    expect(await repo.undo(archived), isTrue);
    await repo.startDuration(used.id, day(5));
    expect(
      await repo.delete(used.id, archived: false, confirmedConsequences: first),
      isFalse,
    );
    await repo.stopDuration(
      used.id,
      (await repo.read()).durationSessions[used.id]!,
    );
    await repo.setValue(used.id, day(3), 7);
    expect(
      await repo.delete(used.id, archived: false, confirmedConsequences: first),
      isFalse,
    );
    expect((await repo.read()).entry(used, day(2))?.value, 5);
    final refreshed = await repo.deletionConsequences(used);
    expect(
      await repo.delete(
        used.id,
        archived: false,
        confirmedConsequences: refreshed,
      ),
      isTrue,
    );
    final after = await repo.read();
    expect(after.trackers.single.id, retained.id);
    expect(after.entry(retained, day(2))?.value, 12);
    expect(after.entries[used.id], isNull);
    expect(await config.definitions(), isEmpty);
    expect(await config.pins(), isEmpty);
    expect(await goals.read(), isEmpty);
  });

  test('Restore preserves identity and excludes archive gaps from habit statistics', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var now = day(2);
    final repo = TrackerRepository(db, clock: () => now);
    final tracker = await create(repo, TrackerKind.daily, 'Habit');
    await repo.setValue(tracker.id, day(1), true);
    await repo.archive(tracker.id);
    now = day(7);
    await repo.restore(tracker.id);
    expect(await repo.setValue(tracker.id, day(4), true), isNull);
    await repo.setValue(tracker.id, day(7), true);
    final data = await repo.read();
    final restored = data.trackers.single;
    expect(restored.id, tracker.id);
    expect(restored.archived, isNull);
    expect(restored.covers(day(2)), isTrue);
    expect(restored.covers(day(3)), isFalse);
    expect(restored.covers(day(7)), isTrue);
    expect(HabitProgress.calculate(restored, data, now).current, 2);
    final totals = (await stats(
      db,
      repo,
      now,
    )).tracker(restored, (start: day(1), end: now));
    expect(totals.eligible, 3);
    expect(totals.positive, 2);
  });

  test('Permanent deletion rolls back as a unit and keeps comparison and archived results after reopening', () async {
    final directory = await Directory.systemTemp.createTemp('odin-lifecycle-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/odin.sqlite');
    final db = OdinDatabase(NativeDatabase(file));
    final repo = TrackerRepository(db, clock: () => day(10));
    final config = AnalyticsConfig(db);
    final goals = GoalRepository(db);
    final removed = await create(repo, TrackerKind.numeric, 'Removed tracker');
    final retained = await create(
      repo,
      TrackerKind.numeric,
      'Retained tracker',
    );
    await repo.setValue(removed.id, day(2), -4);
    await repo.setValue(retained.id, day(3), 9);
    final removedSource = 'tracker:${removed.id}';
    final retainedSource = 'tracker:${retained.id}';
    for (final (id, source, view) in [
      ('plain', removedSource, WidgetView.metric),
      ('comparison', removedSource, WidgetView.comparison),
      ('overlay', retainedSource, WidgetView.line),
      ('undo', removedSource, WidgetView.metric),
    ]) {
      final definition = AnalyticsWidgetDefinition(
        id: id,
        title: id,
        sourceId: source,
        view: view,
        measure: WidgetMeasure.total,
        compareTrackerId: id == 'overlay' ? removed.id : null,
        comparisonMetrics: id == 'comparison'
            ? [(sourceId: retainedSource, measure: WidgetMeasure.total)]
            : [],
      );
      await config.saveWidget(
        definition,
        placeOnWindows: true,
        pin: id == 'undo' ? null : ChartPin.forWidget(definition, true),
      );
    }
    final removal = (await config.removeWidgets(true, {'undo'}))!;
    final active = goalFor(removed, 'active');
    final archived = goalFor(removed, 'archived');
    for (final goal in [active, archived]) {
      await goals.save(goal, windows: true, todayPin: true, place: true);
    }
    await goals.archive(archived, await stats(db, repo, day(9)), day(9));
    final archivedResult = (await goals.read()).last.finalResult!.toJson();
    final archiveOperation = (await repo.archive(removed.id))!;
    final warning = await repo.deletionConsequences(removed);
    expect(
      warning.join(' '),
      allOf(
        contains('plain'),
        contains('comparison'),
        contains('archived result kept'),
      ),
    );
    await db.customStatement("""
      CREATE TRIGGER reject_tracker_deletion BEFORE DELETE ON trackers
      BEGIN SELECT RAISE(ABORT, 'test failure'); END
      """);
    await expectLater(repo.delete(removed.id, archived: true), throwsException);
    expect((await repo.read()).trackers, hasLength(2));
    expect(
      (await config.definitions()).map((item) => item.id),
      contains('plain'),
    );
    expect(await goals.read(), hasLength(2));
    await db.customStatement('DROP TRIGGER reject_tracker_deletion');
    expect(await repo.delete(removed.id, archived: true), isTrue);
    expect(await repo.undo(archiveOperation), isFalse);
    expect(await config.undoWidgetRemoval(removal), isFalse);
    await db.close();

    final reopened = OdinDatabase(NativeDatabase(file));
    addTearDown(reopened.close);
    final persisted = AnalyticsConfig(reopened);
    final definitions = {
      for (final item in await persisted.definitions()) item.id: item,
    };
    expect(definitions.keys.toSet(), {'comparison', 'overlay'});
    expect(definitions['comparison']!.sourceId, retainedSource);
    expect(definitions['comparison']!.comparisonMetrics, isEmpty);
    expect(definitions['overlay']!.compareTrackerId, isNull);
    expect(
      (await persisted.placements(true)).map((item) => item.id).toSet(),
      definitions.keys.toSet(),
    );
    expect((await persisted.pins()).map((item) => item.definitionId).toSet(), {
      'comparison',
      'overlay',
      'archived',
    });
    final savedGoal = (await GoalRepository(reopened).read()).single;
    expect(savedGoal.sourceId, isNull);
    expect(savedGoal.finalResult!.toJson(), archivedResult);
    final savedTrackers = await TrackerRepository(reopened).read();
    expect(savedTrackers.trackers.single.id, retained.id);
    expect(savedTrackers.value(retained, day(3)), 9);
    expect(
      (await reopened.customSelect('PRAGMA integrity_check').getSingle())
          .data
          .values
          .single,
      'ok',
    );
    expect(
      await reopened.customSelect('PRAGMA foreign_key_check').get(),
      isEmpty,
    );
  });

  test(
    'Goals treat recorded zero as use and honor both archive pin choices',
    () async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => day(5));
      final tracker = await create(repo, TrackerKind.counter, 'Counter');
      final goals = GoalRepository(db);
      final config = AnalyticsConfig(db);
      final empty = goalFor(tracker, 'empty');
      await goals.save(empty, windows: true, todayPin: true, place: true);
      expect(await goals.delete(empty.id, day(5), archived: false), isTrue);
      expect(await config.pins(), isEmpty);
      final used = goalFor(tracker, 'used');
      final unpin = goalFor(tracker, 'unpin');
      await repo.setValue(tracker.id, day(2), 0);
      for (final goal in [used, unpin]) {
        await goals.save(goal, windows: false, todayPin: true, place: true);
        expect(await goals.delete(goal.id, day(5), archived: false), isFalse);
      }
      final snapshot = await stats(db, repo, day(5));
      await goals.archive(used, snapshot, day(5));
      await goals.archive(unpin, snapshot, day(5), keepToday: false);
      expect((await config.pins()).single.definitionId, used.id);
      expect(
        (await goals.read()).every((goal) => goal.finalResult!.value == 0),
        isTrue,
      );
      expect(await goals.delete(used.id, day(5), archived: true), isTrue);
      expect(await config.pins(), isEmpty);
      expect((await repo.read()).value(tracker, day(2)), 0);
    },
  );

  test('Goals catch up after reopening at the 72-hour boundary', () async {
    final directory = await Directory.systemTemp.createTemp('odin-goal-clock-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/odin.sqlite');
    final db = OdinDatabase(NativeDatabase(file));
    final started = day(2, 8);
    final repo = TrackerRepository(db, clock: () => started);
    final tracker = await create(repo, TrackerKind.counter, 'Count');
    await repo.setValue(tracker.id, started, 5);
    final goal = goalFor(tracker, 'deadline', target: 5);
    final maintenance = Goal(
      id: 'ongoing',
      sourceId: goal.sourceId,
      measure: WidgetMeasure.average,
      start: day(1),
      target: 4,
    );
    final goals = GoalRepository(db);
    await goals.save(goal, windows: false, todayPin: true, place: true);
    await goals.save(maintenance);
    await goals.reconcile(await stats(db, repo, started), started);
    expect((await goals.read()).first.achievedAt, started);
    final justBefore = started.add(const Duration(hours: 72, seconds: -1));
    await goals.reconcile(await stats(db, repo, justBefore), justBefore);
    expect((await goals.read()).first.archived, isFalse);
    await db.close();

    final reopened = OdinDatabase(NativeDatabase(file));
    addTearDown(reopened.close);
    final after = started.add(const Duration(hours: 72));
    final reopenedGoals = GoalRepository(reopened);
    final reopenedTrackers = TrackerRepository(reopened, clock: () => after);
    await reopenedGoals.reconcile(
      await stats(reopened, reopenedTrackers, after),
      after,
    );
    final saved = await reopenedGoals.read();
    expect(saved.first.achievedAt, started);
    expect(saved.first.finalResult!.status, GoalStatus.achieved);
    expect(saved.first.finalResult!.value, 5);
    expect(saved.last.archived, isFalse);
    final config = AnalyticsConfig(reopened);
    expect((await config.pins()).single.definitionId, goal.id);
    expect(
      (await config.todayDefinitions()).first.linkedGoal!.archived,
      isTrue,
    );
  });

  test('Widget removal preserves a retained pin or restores the removed pin with Undo', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final config = AnalyticsConfig(db);
    final definition = AnalyticsWidgetDefinition(
      id: 'widget',
      sourceId: GeneralSource.tasks.id,
      view: WidgetView.metric,
      measure: WidgetMeasure.total,
    );
    final placement = ChartPin.forWidget(
      definition,
      true,
    ).copyWith(period: StatsPeriod.year, width: PanelWidth.full);
    await config.saveWidget(definition, placeOnWindows: true, pin: placement);
    await config.setTodayPin(definition, true, pinned: true);
    expect((await config.pins()).single.toJson(), placement.toJson());
    final keep = (await config.removeWidgets(true, {definition.id}))!;
    expect((await config.pins()).single.toJson(), placement.toJson());
    expect((await config.definitions()).single.id, definition.id);
    expect(await config.undoWidgetRemoval(keep), isTrue);
    final remove = (await config.removeWidgets(true, {
      definition.id,
    }, removeToday: true))!;
    expect(await config.pins(), isEmpty);
    expect(await config.definitions(), isEmpty);
    expect(await config.undoWidgetRemoval(remove), isTrue);
    expect((await config.pins()).single.toJson(), placement.toJson());
  });
}
