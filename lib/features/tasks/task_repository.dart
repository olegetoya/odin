import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/day.dart';
import '../../core/persistence/database.dart';
import '../../core/persistence/local_changes.dart';
import '../../core/record_id.dart';
import 'task.dart';
import 'schedule_conflicts.dart';

class TaskRepository {
  TaskRepository(this.db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final OdinDatabase db;
  final DateTime Function() _clock;
  DateTime get today => localDay(_clock());

  Future<List<Task>> _tasks([DateTime? day]) async => [
    for (final row
        in await db
            .customSelect(
              'SELECT * FROM tasks WHERE deleted = 0'
              '${day == null ? '' : ' AND day = ?'} ORDER BY position, id',
              variables: [if (day != null) Variable(dayKey(day))],
            )
            .get())
      Task(Map.unmodifiable(row.data)),
  ];

  Future<TaskPlan> read() async => TaskPlan(await _tasks());

  Stream<TaskPlan> watch() => db.watchLocal('tasks', read);

  Future<List<TaskEvent>> history(DateTime day) async => [
    for (final row
        in await db
            .customSelect(
              '''SELECT kind, occurred_at, before_json, after_json
         FROM task_events JOIN sync_outbox ON operation_id = sync_outbox.id
         WHERE day = ? ORDER BY sync_outbox.rowid DESC, task_events.rowid''',
              variables: [Variable(dayKey(day))],
            )
            .get())
      TaskEvent(
        row.read<String>('kind'),
        DateTime.parse(row.read<String>('occurred_at')),
        _decode(row.readNullable<String>('before_json')),
        _decode(row.read<String>('after_json'))!,
      ),
  ];

  Task? _decode(String? json) => json == null
      ? null
      : Task(Map.unmodifiable(jsonDecode(json) as Map<String, dynamic>));

  Map<String, Object?> _fields(TaskDraft draft) {
    final title = draft.title.trim();
    if (title.isEmpty || !draft.validTime) {
      throw ArgumentError('Invalid task details');
    }
    return {
      'title': title,
      'start_minute': draft.startMinute,
      if (db.schemaVersion >= 9) 'end_minute': draft.endMinute,
      if (db.schemaVersion >= 9) 'ends_next_day': draft.endsNextDay ? 1 : 0,
      'reminder_minutes': draft.reminderMinutes,
    };
  }

  Task _new(DateTime day, int position, Map<String, Object?> fields) => Task({
    'id': newRecordId(),
    'day': dayKey(day),
    ...fields,
    'position': position,
    'done': 0,
    'source_id': null,
    'moved_to': null,
    'deleted': 0,
  });

  Future<void> checkConflicts(
    DateTime day,
    TaskDraft draft, {
    String? excludeId,
    Set<ScheduleConflict> accepted = const {},
  }) async {
    if (draft.startMinute == null) return;
    final nearby = [
      for (final offset in [-1, 0, 1]) ...await _tasks(localDay(day, offset)),
    ];
    final conflicts = conflictsFor(day, draft, nearby, excludeId: excludeId);
    final unexpected = conflicts
        .where((item) => !accepted.contains(item))
        .toList();
    if (unexpected.isNotEmpty) throw ScheduleConflictWarning(unexpected);
  }

  Future<String?> saveScheduled(
    DateTime day,
    TaskDraft draft, {
    Task? existing,
    Set<ScheduleConflict> accepted = const {},
  }) => _change(existing == null ? 'add' : 'edit', () async {
    final fields = _fields(draft);
    if (existing == null) {
      await checkConflicts(day, draft, accepted: accepted);
      return [(null, _new(day, await _next(day), fields))];
    }
    final before = (await _selected(existing.day, {existing.id})).singleOrNull;
    if (before == null ||
        fields.entries.every((e) => before.data[e.key] == e.value)) {
      return [];
    }
    if (before.startMinute != draft.startMinute ||
        before.endMinute != draft.endMinute ||
        before.endsNextDay != draft.endsNextDay) {
      await checkConflicts(
        before.day,
        draft,
        excludeId: before.id,
        accepted: accepted,
      );
    }
    return [(before, before.change(fields))];
  });

  Future<int> _next(DateTime day) async {
    final row = await db
        .customSelect(
          'SELECT COALESCE(MAX(position), -1) + 1 AS position FROM tasks WHERE day = ?',
          variables: [Variable(dayKey(day))],
        )
        .getSingle();
    return row.read<int>('position');
  }

  Future<String?> add(DateTime day, Iterable<TaskDraft> drafts) =>
      _change('add', () async {
        var position = await _next(day);
        return [
          for (final draft in drafts)
            (null, _new(day, position++, _fields(draft))),
        ];
      });

  Future<String?> edit(Task task, TaskDraft draft) =>
      saveScheduled(task.day, draft, existing: task);

  Future<String?> complete(Task task, bool done) =>
      _update('completion', task, {'done': done ? 1 : 0});

  Future<String?> _update(
    String kind,
    Task task,
    Map<String, Object?> values,
  ) => _change(kind, () async {
    final current = await _selected(task.day, {task.id});
    if (current.isEmpty ||
        values.entries.every(
          (entry) => current.single.data[entry.key] == entry.value,
        )) {
      return [];
    }
    final before = current.single;
    return [(before, before.change(values))];
  });

  Future<List<Task>> _selected(DateTime day, Set<String> ids) async =>
      (await _tasks(day)).where((task) => ids.contains(task.id)).toList();

  Future<String?> delete(DateTime day, Set<String> ids) => _change(
    'delete',
    () async => [
      for (final task in await _selected(day, ids))
        (task, task.change({'deleted': 1})),
    ],
  );

  Future<String?> reorder(
    DateTime day,
    String id,
    int index, {
    bool sameStart = false,
  }) => _change('reorder', () async {
    final tasks = await _tasks(day);
    final picked = tasks.where((task) => task.id == id).firstOrNull;
    if (picked == null) return [];
    final group = tasks
        .where(
          (task) =>
              task.done == picked.done &&
              (!sameStart || task.startMinute == picked.startMinute),
        )
        .toList();
    final remaining = group.where((task) => task.id != id).toList();
    remaining.insert(index.clamp(0, remaining.length), picked);
    return [
      for (var i = 0; i < group.length; i++)
        if (group[i].id != remaining[i].id)
          (remaining[i], remaining[i].change({'position': group[i].position})),
    ];
  });

  Future<bool> undo(String operation) async =>
      await _change('undo', () async {
        final rows = await db
            .customSelect(
              '''SELECT before_json, after_json, tasks.revision
             FROM task_events JOIN tasks ON task_events.task_id = tasks.id
             JOIN sync_outbox ON operation_id = sync_outbox.id
             WHERE operation_id = ? AND sync_outbox.kind NOT IN ('move', 'copy')''',
              variables: [Variable(operation)],
            )
            .get();
        if (rows.any((row) => row.read<String>('revision') != operation)) {
          return [];
        }
        return [
          for (final row in rows)
            (
              _decode(row.read<String>('after_json'))!,
              _decode(row.readNullable<String>('before_json')) ??
                  _decode(row.read<String>('after_json'))!
                      .change({'deleted': 1}),
            ),
        ];
      }, undoes: operation) !=
      null;

  Future<String?> _change(
    String kind,
    Future<List<(Task?, Task)>> Function() changes, {
    String? undoes,
  }) async {
    final operation = await db.transaction(() async {
      final entries = await changes();
      if (entries.isEmpty) return null;
      final id = newRecordId();
      final now = _clock().toUtc().toIso8601String();
      await db.customStatement(
        'INSERT INTO sync_outbox(id, kind, occurred_at, undoes) VALUES (?, ?, ?, ?)',
        [id, kind, now, undoes],
      );
      for (final (before, next) in entries) {
        final after = next.change({
          'created_at': next.data['created_at'] ?? now,
          'updated_at': now,
          'revision': id,
        });
        final columns = after.data.keys.toList();
        await db.customStatement(
          'INSERT INTO tasks (${columns.join(', ')}) '
          'VALUES (${List.filled(columns.length, '?').join(', ')}) '
          'ON CONFLICT(id) DO UPDATE SET '
          '${columns.where((name) => name != 'id').map((name) => '$name = excluded.$name').join(', ')}',
          columns.map((column) => after.data[column]).toList(),
        );
        await db.customStatement(
          'INSERT INTO task_events VALUES (?, ?, ?, ?, ?)',
          [
            id,
            after.id,
            dayKey(after.day),
            before == null ? null : jsonEncode(before.data),
            jsonEncode(after.data),
          ],
        );
      }
      return id;
    });
    if (operation != null) db.notifyUpdates({const TableUpdate('tasks')});
    return operation;
  }
}
