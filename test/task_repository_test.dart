import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task.dart';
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
      'first tie',
      'second tie',
      'late start',
      'untimed first',
      'untimed second',
      'completed timed',
      'completed untimed',
      'moved',
    ]);
    expect(
      displayTasks([
        for (final item in tasks)
          item.id == 'late start' ? item.change({'start_minute': 120}) : item,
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
    'Quick add, completion, editing and undo preserve independent order',
    () async {
      expect((await tasks.read()).completion(day, day), isNull);
      await tasks.add(day, TaskDraft.lines(' First \r\n\r\n Second\n Third '));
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

  test(
    'Copy appends the original plan order, timing and fresh status',
    () async {
      await tasks.add(day, [
        const TaskDraft('Timed', startMinute: 1, reminderMinutes: 60),
        const TaskDraft('Untimed'),
      ]);
      await tasks.add(tomorrow, [const TaskDraft('Existing')]);
      final source = await on(day);
      await tasks.complete(source.first, true);
      final copy = await tasks.copy(day, tomorrow);
      final target = await on(tomorrow);
      expect(target.map((task) => task.title), [
        'Existing',
        'Timed',
        'Untimed',
      ]);
      expect(target[1].id, isNot(source.first.id));
      expect(
        (target[1].startMinute, target[1].reminderMinutes, target[1].done),
        (1, 60, false),
      );
      expect(target.every((task) => !task.done), isTrue);
      expect(await tasks.undo(copy!), isTrue);
      expect((await on(tomorrow)).single.title, 'Existing');
    },
  );

  test(
    'Batch move retains the source result and supports atomic undo',
    () async {
      await tasks.add(day, [
        const TaskDraft('Done'),
        const TaskDraft('Move', startMinute: 570, reminderMinutes: 10),
        const TaskDraft('Also move'),
      ]);
      final source = await on(day);
      await tasks.complete(source.first, true);
      final ids = source.map((task) => task.id).toSet();
      expect(await tasks.move(day, day, ids), isNull);
      final move = await tasks.move(day, tomorrow, ids);
      final dest = await on(tomorrow);
      expect(dest.map((task) => task.title), ['Move', 'Also move']);
      expect(dest.first.sourceId, source[1].id);
      expect((dest.first.startMinute, dest.first.reminderMinutes), (570, 10));
      expect(await tasks.move(day, tomorrow, ids), isNull);
      expect((await tasks.read()).completion(day, day), closeTo(1 / 3, .0001));
      expect((await on(day))[1].movedTo, tomorrow);
      expect(await tasks.complete(source[1], true), isNull);
      expect(
        (await tasks.history(day)).where((event) => event.kind == 'move'),
        hasLength(2),
      );
      expect(await tasks.undo(move!), isTrue);
      expect(await on(tomorrow), isEmpty);
      expect((await on(day))[1].pending, isTrue);
    },
  );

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
      final operation = await legacyTasks.move(day, tomorrow, {original.id});
      await legacy.close();

      legacy = OdinDatabase(NativeDatabase(file));
      try {
        legacyTasks = TaskRepository(legacy);
        expect(await legacy.preferences(), {'accent': 123});
        expect((await legacyTasks.read()).on(day).single.movedTo, tomorrow);
        expect((await legacyTasks.history(day)).first.kind, 'move');
        expect(await legacyTasks.undo(operation!), isTrue);
        expect((await legacyTasks.read()).on(day).single.id, original.id);
        expect((await legacyTasks.read()).on(tomorrow), isEmpty);
      } finally {
        await legacy.close();
      }
    },
  );
}
