import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/schedule_conflicts.dart';
import 'package:odin/features/tasks/task_repository.dart';

void main() {
  test('Display groups by status and start time with stable manual ties', () {
    Task record(
      String id,
      int position, {
      int? time,
      bool done = false,
      bool moved = false,
    }) => Task({
      'id': id,
      'position': position,
      'start_minute': time,
      'done': done ? 1 : 0,
      'moved_to': moved ? '2026-12-10' : null,
    });
    final tasks = [
      record('untimed second', 9),
      record('late start', 0, time: 600),
      record('moved', 1, time: 100, moved: true),
      record('second tie', 8, time: 240),
      record('completed untimed', 0, done: true),
      record('first tie', 4, time: 240),
      record('untimed first', 6),
      record('completed timed', 2, done: true, time: 45),
    ];
    expect(displayTasks(tasks).map((task) => task.id), [
      'moved',
      'first tie',
      'second tie',
      'late start',
      'untimed first',
      'untimed second',
      'completed timed',
      'completed untimed',
    ]);
    expect(
      displayTasks([
        for (final item in tasks)
          item.id == 'late start' ? item.change({'start_minute': 60}) : item,
      ]).first.id,
      'late start',
    );
  });

  final day = DateTime(2026, 12, 31);
  final tomorrow = DateTime(2027, 1, 1);
  late OdinDatabase db;
  late TaskRepository tasks;

  setUp(() {
    db = OdinDatabase(NativeDatabase.memory());
    tasks = TaskRepository(db);
  });
  tearDown(() => db.close());

  Future<List<Task>> on(DateTime date) async => (await tasks.read()).on(date);

  test(
    'Task creation, completion, editing and undo preserve independent order',
    () async {
      expect((await tasks.read()).completion(day, day), isNull);
      await tasks.add(day, [
        const TaskDraft(' First '),
        const TaskDraft('Second'),
        const TaskDraft('Third'),
      ]);
      var rows = await on(day);
      expect(rows.map((task) => task.title), ['First', 'Second', 'Third']);
      expect((await tasks.read()).completion(day, day), 0);
      expect(
        rows.first.id,
        matches(
          r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
        ),
      );
      final completion = await tasks.complete(rows[1], true);
      expect(await tasks.complete(rows[1], true), isNull);
      await tasks.reorder(day, rows[2].id, 0);
      rows = await on(day);
      expect(rows.map((task) => task.title), ['Third', 'Second', 'First']);
      expect(await tasks.undo(completion!), isTrue);
      final edit = await tasks.edit(
        rows.last,
        const TaskDraft('Edited', startMinute: 540, reminderMinutes: 45),
      );
      final edited = (await on(day)).last;
      expect(
        (edited.title, edited.startMinute, edited.reminderMinutes),
        ('Edited', 540, 45),
      );
      expect(await tasks.undo(edit!), isTrue);
      expect((await on(day)).last.title, 'First');
      expect(await tasks.undo(edit), isFalse);
    },
  );

  test('Night intervals, endpoints, and point conflicts are checked in the write transaction', () async {
    await tasks.saveScheduled(
      day,
      const TaskDraft(
        'Night',
        startMinute: 1320,
        endMinute: 120,
        endsNextDay: true,
      ),
    );
    await tasks.saveScheduled(
      tomorrow,
      const TaskDraft('After', startMinute: 120),
    );
    const point = TaskDraft('Inside', startMinute: 90);
    final conflicts = conflictsFor(tomorrow, point, await on(day));
    expect(conflicts.single.minutes, isNull);
    await expectLater(
      tasks.saveScheduled(tomorrow, point),
      throwsA(isA<ScheduleConflictWarning>()),
    );
    expect(await on(tomorrow), hasLength(1));
    await tasks.saveScheduled(tomorrow, point, accepted: conflicts.toSet());
    expect(await on(tomorrow), hasLength(2));
    await expectLater(
      tasks.saveScheduled(
        day,
        const TaskDraft('Invalid', startMinute: 1320, endMinute: 120),
      ),
      throwsArgumentError,
    );
    final night = (await on(day)).single;
    expect(night.draft.duration, 240);
    await tasks.saveScheduled(day, night.draft, existing: night);
    expect(await on(day), hasLength(1));
  });

  test(
    'Batch deletion, rollback and stale undo keep state consistent',
    () async {
      await expectLater(
        tasks.add(day, [
          const TaskDraft('Valid'),
          const TaskDraft('Invalid', reminderMinutes: 3),
        ]),
        throwsArgumentError,
      );
      expect(await tasks.history(day), isEmpty);
      await Future.wait([
        tasks.add(day, [const TaskDraft('One')]),
        tasks.add(day, [const TaskDraft('Two')]),
      ]);
      final source = await on(day);
      expect(source.map((task) => task.position), [0, 1]);
      final deleted = await tasks.delete(
        day,
        source.map((task) => task.id).toSet(),
      );
      expect((await tasks.read()).completion(day, day), isNull);
      await tasks.add(day, [const TaskDraft('Three')]);
      expect(await tasks.undo(deleted!), isTrue);
      expect((await on(day)).map((task) => task.position), [0, 1, 2]);
      final edit = await tasks.edit(source.first, const TaskDraft('A'));
      await tasks.edit(source.first, const TaskDraft('B'));
      expect(await tasks.undo(edit!), isFalse);
      expect((await on(day)).first.title, 'B');
    },
  );

  test(
    'A v1 database upgrades in place and retains task history on reopen',
    () async {
      final dir = await Directory.systemTemp.createTemp('odin-tasks-test');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/legacy.sqlite');
      var legacy = OdinDatabase(
        NativeDatabase(
          file,
          setup: (sql) {
            sql.execute(
              'CREATE TABLE local_preferences (name TEXT PRIMARY KEY NOT NULL, value INTEGER NOT NULL)',
            );
            sql.execute("INSERT INTO local_preferences VALUES ('accent', 123)");
            sql.execute('PRAGMA user_version=1');
          },
        ),
      );
      expect(await legacy.preferences(), {'accent': 123});
      var legacyTasks = TaskRepository(legacy);
      await legacyTasks.add(day, [const TaskDraft('Persist me')]);
      final original = (await legacyTasks.read()).on(day).single;
      await legacy.customStatement(
        'UPDATE tasks SET moved_to = ? WHERE id = ?',
        ['2027-01-01', original.id],
      );
      await legacyTasks.add(tomorrow, [const TaskDraft('Persist me')]);
      await legacy.close();

      legacy = OdinDatabase(NativeDatabase(file));
      try {
        legacyTasks = TaskRepository(legacy);
        expect(await legacy.preferences(), {'accent': 123});
        final source = (await legacyTasks.read()).on(day).single;
        final target = (await legacyTasks.read()).on(tomorrow).single;
        expect(source.id, original.id);
        expect(source.legacyTransferred, isTrue);
        expect(source.done, isFalse);
        expect(target.id, isNot(source.id));
        expect(target.endMinute, isNull);
      } finally {
        await legacy.close();
      }
    },
  );
}
