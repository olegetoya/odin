import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/day.dart';
import '../../core/persistence/database.dart';
import '../../core/persistence/local_changes.dart';
import '../../core/record_id.dart';
import 'task.dart';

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
    final start = draft.startMinute;
    final reminder = draft.reminderMinutes;
    if (title.isEmpty ||
        (start != null && (start < 0 || start >= 1440)) ||
        (reminder != null && (start == null || reminder < 0))) {
      throw ArgumentError('Invalid task details');
    }
    return {
      'title': title,
      'start_minute': start,
      'reminder_minutes': reminder,
    };
  }

  Task _new(
    DateTime day,
    int position,
    Map<String, Object?> fields, {
    String? source,
  }) => Task({
    'id': newRecordId(),
    'day': dayKey(day),
    ...fields,
    'position': position,
    'done': 0,
    'source_id': source,
    'moved_to': null,
    'deleted': 0,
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
      _update('edit', task, _fields(draft));

  Future<String?> complete(Task task, bool done) =>
      _update('completion', task, {'done': done ? 1 : 0});

  Future<String?> _update(
    String kind,
    Task task,
    Map<String, Object?> values,
  ) => _change(kind, () async {
    final current = await _selected(task.day, {task.id});
    if (current.isEmpty ||
        current.single.movedTo != null ||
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
        if (task.movedTo == null) (task, task.change({'deleted': 1})),
    ],
  );

  Future<String?> copy(DateTime from, DateTime to) => _change('copy', () async {
    if (dayKey(from) == dayKey(to)) return [];
    final source = await _tasks(from);
    var position = await _next(to);
    return [
      for (final task in source)
        (
          null,
          _new(
            to,
            position++,
            _fields(
              TaskDraft(
                task.title,
                startMinute: task.startMinute,
                reminderMinutes: task.reminderMinutes,
              ),
            ),
          ),
        ),
    ];
  });

  Future<String?> move(DateTime from, DateTime to, Set<String> ids) => _change(
    'move',
    () async {
      if (dayKey(from) == dayKey(to)) return [];
      final tasks = (await _selected(from, ids)).where((task) => task.pending);
      var position = await _next(to);
      return [
        for (final task in tasks) ...[
          (task, task.change({'moved_to': dayKey(to)})),
          (
            null,
            _new(
              to,
              position++,
              _fields(
                TaskDraft(
                  task.title,
                  startMinute: task.startMinute,
                  reminderMinutes: task.reminderMinutes,
                ),
              ),
              source: task.id,
            ),
          ),
        ],
      ];
    },
  );

  Future<String?> reorder(
    DateTime day,
    String id,
    int index, {
    bool sameStart = false,
  }) => _change('reorder', () async {
    final tasks = (await _tasks(day))
        .where((task) => task.movedTo == null)
        .toList();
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
             WHERE operation_id = ?''',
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
