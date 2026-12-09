import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odin/core/day.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/habit_progress.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

final monday = DateTime(2026, 12, 28);
DateTime day(int offset) => localDay(monday, offset);

TrackerDraft draft(
  TrackerKind kind, {
  int target = 1,
  DateTime? start,
  int xp = 10,
  TrackerUnit? unit,
  num? limit,
}) => TrackerDraft(
  title: kind.label,
  kind: kind,
  icon: TrackerIcon.book,
  start: start ?? monday,
  unit: unit ?? kind.units.first,
  target: target,
  completionXp: xp,
  limit: limit,
);

void main() {
  group('Tracker repository', () {
    late OdinDatabase db;
    late DateTime now;
    late TrackerRepository repository;

    setUp(() {
      now = day(20);
      db = OdinDatabase(NativeDatabase.memory());
      repository = TrackerRepository(db, clock: () => now);
    });
    tearDown(() => db.close());

    Future<Tracker> create(TrackerDraft settings) async {
      await repository.create(settings);
      return (await repository.read()).trackers.last;
    }

    Future<HabitProgress> progress(Tracker tracker) async =>
        HabitProgress.calculate(tracker, await repository.read(), now);

    test('Daily streaks distinguish missing and false, keep today open and recalculate on historical edits', () async {
      final tracker = await create(draft(TrackerKind.daily));
      now = day(4);
      await repository.setValue(tracker.id, day(0), true);
      expect(await repository.setValue(tracker.id, day(0), true), isNull);
      await repository.setValue(tracker.id, day(1), true);
      await repository.setValue(tracker.id, day(2), false);
      await repository.setValue(tracker.id, day(3), true);
      expect(await repository.setValue(tracker.id, day(5), true), isNull);
      expect(await repository.setValue(tracker.id, day(-1), true), isNull);
      var stats = await progress(tracker);
      expect((stats.current, stats.best, stats.total), (1, 2, 3));
      final snapshot = await repository.read();
      expect(snapshot.entry(tracker, day(2))?.value, false);
      expect(snapshot.entry(tracker, now), isNull);
      final fix = await repository.setValue(tracker.id, day(2), true);
      stats = await progress(tracker);
      expect((stats.current, stats.best, stats.total), (4, 4, 4));
      expect(await repository.undo(fix!), isTrue);
      now = day(5);
      stats = await progress(tracker);
      expect((stats.current, stats.best, stats.total), (0, 2, 3));
    });

    test('Weekly goal and XP revisions activate the following Monday across a new year', () async {
      final tracker = await create(draft(TrackerKind.weekly, target: 2));
      now = day(4);
      await repository.setValue(tracker.id, day(0), true);
      await repository.setValue(tracker.id, day(2), true);
      await repository.edit(
        tracker.id,
        draft(TrackerKind.weekly, target: 3, xp: 20),
      );
      final superseded = await repository.edit(
        tracker.id,
        draft(TrackerKind.weekly, target: 4, xp: 30),
      );
      final snapshot = await repository.read();
      expect(snapshot.goals[tracker.id], hasLength(2));
      expect(
        (
          snapshot.goal(tracker, day(6))?.target,
          snapshot.goal(tracker, day(6))?.completionXp,
        ),
        (2, 10),
      );
      expect(
        (
          snapshot.goal(tracker, day(7))?.target,
          snapshot.goal(tracker, day(7))?.completionXp,
        ),
        (4, 30),
      );
      expect(await repository.undo(superseded!), isTrue);
      now = day(8);
      await repository.setValue(tracker.id, now, true);
      var stats = await progress(tracker);
      expect((stats.current, stats.weekCount, stats.weekTarget), (1, 1, 3));
      now = day(14);
      stats = await progress(tracker);
      expect((stats.current, stats.best, stats.total), (0, 1, 3));
      await repository.setValue(tracker.id, day(9), true);
      await repository.setValue(tracker.id, day(10), true);
      stats = await progress(tracker);
      expect((stats.current, stats.best, stats.total), (2, 2, 5));
    });

    test('A partial first week cannot break a weekly streak on an impossible target', () async {
      final tracker = await create(
        draft(TrackerKind.weekly, target: 7, start: day(5)),
      );
      now = day(12);
      for (var offset = 5; offset <= 12; offset++) {
        await repository.setValue(tracker.id, day(offset), true);
      }
      var stats = await progress(tracker);
      expect((stats.current, stats.weekCount, stats.total), (0, 6, 8));
      now = day(13);
      await repository.setValue(tracker.id, now, true);
      stats = await progress(tracker);
      expect(
        (stats.current, stats.best, stats.weekCount, stats.total),
        (1, 1, 7, 9),
      );
    });

    test('Legacy protected misses preserve historical daily streaks', () async {
      final tracker = await create(draft(TrackerKind.daily));
      now = day(2);
      await repository.setValue(tracker.id, day(0), true);
      await db.customStatement(
        'INSERT INTO legacy_habit_protection VALUES (?)',
        [dayKey(day(1))],
      );
      await repository.setValue(tracker.id, now, true);
      expect((await progress(tracker)).current, 2);
      now = day(4);
      expect((await progress(tracker)).current, 0);
    });

    test('Freeze protects only misses and counts real weekly goals', () async {
      final daily = await create(draft(TrackerKind.daily));
      final second = await create(draft(TrackerKind.daily));
      final weekly = await create(draft(TrackerKind.weekly, target: 1));
      now = day(5);
      await repository.setValue(daily.id, now, true);
      await repository.setValue(second.id, now, true);
      await repository.setValue(weekly.id, now, true);
      now = day(6);
      await repository.setFreeze(true);
      expect(await repository.setFreeze(true), isNull);
      now = day(9);
      await repository.setValue(weekly.id, now, true);
      expect((await progress(weekly)).weekFrozen, isFalse);
      expect((await progress(weekly)).current, 2);
      expect((await progress(second)).current, 1);
      await repository.setFreeze(false);
      expect(await repository.setFreeze(false), isNull);
      final conditions = await repository.read();
      expect(conditions.activeFreeze(now), isNull);
      expect(conditions.conditions(day(9)).frozen, isFalse);
      expect(conditions.conditions(day(10)).frozen, isFalse);
      now = day(10);
      await repository.setValue(daily.id, now, true);
      expect((await progress(daily)).current, 1);
      now = day(14);
      await repository.setValue(weekly.id, now, true);
      final stats = await progress(weekly);
      expect((stats.current, stats.best, stats.total), (3, 3, 3));
      expect((await repository.read()).illness, hasLength(1));
    });

    test(
      'Scheduled freeze uses inclusive local dates and ends without a write',
      () async {
        now = day(0);
        await repository.scheduleFreeze(
          start: day(1),
          through: day(3),
          reason: 'Travel',
        );
        expect((await repository.read()).activeFreeze(now), isNull);
        expect(
          (await repository.read()).scheduledFreeze(now)?.reason,
          'Travel',
        );
        await expectLater(
          repository.scheduleFreeze(start: day(2)),
          throwsStateError,
        );
        await expectLater(
          repository.scheduleFreeze(start: day(-1)),
          throwsArgumentError,
        );
        now = day(1);
        expect((await repository.read()).activeFreeze(now), isNotNull);
        now = day(3);
        expect((await repository.read()).activeFreeze(now), isNotNull);
        now = day(4);
        final reloaded = TrackerRepository(db, clock: () => now);
        expect((await reloaded.read()).activeFreeze(now), isNull);
        expect((await reloaded.read()).conditions(day(3)).frozen, isTrue);
      },
    );

    test(
      'Cancellation, replacement and disabling preserve only elapsed dates',
      () async {
        now = day(0);
        await repository.scheduleFreeze(start: day(2));
        await repository.endFreeze(start: day(2), scheduled: true);
        expect((await repository.read()).illness, isEmpty);
        await repository.scheduleFreeze(start: day(2));
        await repository.scheduleFreeze(
          start: day(1),
          through: day(4),
          replacing: day(2),
        );
        now = day(1);
        await repository.endFreeze();
        expect((await repository.read()).illness, isEmpty);
        await repository.scheduleFreeze(start: now, through: day(4));
        await repository.scheduleFreeze(start: day(5));
        now = day(3);
        expect(await repository.setFreezeEnabled(false), isFalse);
        expect(
          await repository.setFreezeEnabled(false, endActive: true),
          isTrue,
        );
        final snapshot = await repository.read();
        expect(snapshot.illness, hasLength(1));
        expect(snapshot.conditions(day(2)).frozen, isTrue);
        expect(snapshot.conditions(day(3)).frozen, isFalse);
        expect(snapshot.scheduledFreeze(now), isNull);
        await expectLater(
          repository.scheduleFreeze(start: now),
          throwsStateError,
        );
      },
    );

    test('Archive, ordering and undo preserve data for past dates', () async {
      final first = await create(
        draft(TrackerKind.numeric, unit: TrackerUnit.kilograms),
      );
      final second = await create(draft(TrackerKind.weekly, target: 3, xp: 15));
      final order = await repository.reorder(second.id, 0);
      expect((await repository.read()).trackers.first.id, second.id);
      expect(await repository.undo(order!), isTrue);
      await repository.setValue(first.id, day(1), 0);
      final archive = await repository.archive(first.id);
      now = day(21);
      var data = await repository.read();
      expect(data.trackers.first.archived, day(20));
      expect(data.entry(first, day(1))?.value, 0);
      expect(await repository.setValue(first.id, day(21), 15), isNull);
      await repository.setValue(first.id, day(1), 2.5);
      expect(await repository.undo(archive!), isTrue);
      data = await repository.read();
      expect(data.trackers.first.archived, isNull);
      expect(data.entry(first, day(1))?.value, 2.5);
    });

    test(
      'Counter steps accumulate and typed values are stored once per day',
      () async {
        final tracker = await create(draft(TrackerKind.counter));
        final first = await repository.setValue(tracker.id, day(0), 0);
        expect(await repository.undo(first!), isTrue);
        expect(await repository.setValue(tracker.id, day(0), 0), isNotNull);
        await Future.wait([
          repository.increment(tracker.id, day(0), 1),
          repository.increment(tracker.id, day(0), 1),
        ]);
        var data = await repository.read();
        expect(data.entries[tracker.id], hasLength(1));
        expect(data.entry(tracker, day(0))?.value, 2);
        await expectLater(
          repository.setValue(tracker.id, day(0), 1.5),
          throwsArgumentError,
        );
        await repository.setValue(tracker.id, day(0), null);
        data = await repository.read();
        expect(data.entry(tracker, day(0))?.value, isNull);
        final eventRows = await db
            .customSelect(
              'SELECT tracker_events.operation_id FROM tracker_events JOIN sync_outbox ON operation_id = sync_outbox.id',
            )
            .get();
        expect(eventRows, isNotEmpty);
        expect(
          (await db.customSelect('SELECT id FROM tracker_entries').get()),
          hasLength(1),
        );
      },
    );

    test('All supported types accept their standard input and limit goals are historical', () async {
      final values = <TrackerKind, Object>{
        TrackerKind.daily: true,
        TrackerKind.weekly: true,
        TrackerKind.numeric: -1.5,
        TrackerKind.counter: 0,
        TrackerKind.duration: 1440,
        TrackerKind.rating: 10,
        TrackerKind.time: 0,
        TrackerKind.limit: 0,
        TrackerKind.text: 'A note',
      };
      for (final item in values.entries) {
        final tracker = await create(
          draft(item.key, limit: item.key == TrackerKind.limit ? 2 : null),
        );
        await repository.setValue(tracker.id, day(0), item.value);
        expect(
          (await repository.read()).entry(tracker, day(0))?.value,
          item.value,
        );
      }
      final tracker = (await repository.read()).trackers.singleWhere(
        (t) => t.kind == TrackerKind.limit,
      );
      await repository.edit(tracker.id, draft(TrackerKind.limit, limit: 3));
      final snapshot = await repository.read();
      expect(snapshot.goal(tracker, now)?.limit, 2);
      expect(snapshot.goal(tracker, localDay(weekStart(now), 7))?.limit, 3);
    });
  });

  test(
    'Migration v2 to v3 retains tasks and tracker history survives reopening',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'odin-trackers-test',
      );
      addTearDown(() => folder.delete(recursive: true));
      final file = File.fromUri(folder.uri.resolve('odin.sqlite'));
      OdinDatabase db = _V2Database(NativeDatabase(file));
      try {
        final tasks = TaskRepository(db);
        await tasks.add(monday, [const TaskDraft('Keep this task')]);
        await db.close();
        db = OdinDatabase(NativeDatabase(file));
        expect(
          (await TaskRepository(db).read()).on(monday).single.title,
          'Keep this task',
        );
        final trackerRepo = TrackerRepository(db, clock: () => monday);
        await trackerRepo.create(draft(TrackerKind.numeric));
        final tracker = (await trackerRepo.read()).trackers.single;
        await trackerRepo.setValue(tracker.id, monday, 0);
        await db.close();
        db = OdinDatabase(NativeDatabase(file));
        final data = await TrackerRepository(db).read();
        expect(data.trackers.single.id, tracker.id);
        expect(data.entry(tracker, monday)?.value, 0);
      } finally {
        await db.close();
      }
    },
  );
}

class _V2Database extends OdinDatabase {
  _V2Database(super.executor);

  @override
  int get schemaVersion => 2;
}
