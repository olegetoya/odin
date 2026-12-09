import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

class _V8 extends OdinDatabase {
  _V8(super.executor);
  @override
  int get schemaVersion => 8;
}

void main() {
  test(
    'v9 upgrades a transfer chain and retains only historical habit protection',
    () async {
      final folder = await Directory.systemTemp.createTemp('odin-planner-');
      addTearDown(() => folder.delete(recursive: true));
      final file = File.fromUri(folder.uri.resolve('odin.sqlite'));
      final db = _V8(NativeDatabase(file));
      final tasks = TaskRepository(db);
      final first = DateTime(2020, 1, 1),
          middle = DateTime(2020, 1, 2),
          last = DateTime(2020, 1, 3);
      String? source;
      final ids = <String>[];
      for (final (index, date) in [first, middle, last].indexed) {
        await tasks.add(date, [
          const TaskDraft('Historical', startMinute: 540, reminderMinutes: 10),
        ]);
        final task = (await tasks.read()).on(date).single;
        ids.add(task.id);
        if (index < 2) {
          await db.customStatement(
            'UPDATE tasks SET source_id = ?, moved_to = ? WHERE id = ?',
            [source, index == 0 ? '2020-01-02' : '2020-01-03', task.id],
          );
        } else {
          await db.customStatement(
            'UPDATE tasks SET source_id = ?, done = 1 WHERE id = ?',
            [source, task.id],
          );
        }
        source = task.id;
      }
      await db.customStatement("""INSERT INTO rest_days VALUES
       ('r1', '2020-01-01', 'tasksAndHabits', 'legacy', 0),
       ('r2', '2020-01-02', 'tasks', 'legacy', 0),
       ('r3', '9999-01-01', 'tasksAndHabits', 'legacy', 0)""");
      await db.customStatement(
        "INSERT INTO analytics_preferences VALUES ('pins', '[{}]')",
      );
      await db.close();
      for (var i = 0; i < 2; i++) {
        final current = OdinDatabase(NativeDatabase(file));
        try {
          final plan = await TaskRepository(current).read();
          final rows = [
            for (final date in [first, middle, last]) plan.on(date).single,
          ];
          expect(rows.map((task) => task.id), ids);
          expect(rows.map((task) => task.done), [false, false, true]);
          expect(rows.map((task) => task.endMinute), [null, null, null]);
          expect(rows.map((task) => task.reminderMinutes), [10, 10, 10]);
          expect(plan.completion(first, last), closeTo(1 / 3, .00001));
          final tracker = await TrackerRepository(current).read();
          expect(tracker.legacyProtection, {first});
          expect(
            await current.customSelect('SELECT * FROM rest_days').get(),
            hasLength(3),
          );
          expect(
            (await current
                    .customSelect(
                      "SELECT value FROM analytics_preferences WHERE name = 'pins'",
                    )
                    .getSingle())
                .read<String>('value'),
            '[{}]',
          );
        } finally {
          await current.close();
        }
      }
    },
  );
}
