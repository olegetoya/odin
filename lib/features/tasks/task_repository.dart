import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/day.dart';
import '../../core/persistence/database.dart';
import '../../core/persistence/local_changes.dart';
import '../../core/record_id.dart';
import 'task.dart';
import 'task_series.dart';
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
              'SELECT * FROM tasks WHERE (deleted = 0${db.schemaVersion >= 10 ? ' OR series_id IS NOT NULL' : ''})'
              '${day == null ? '' : ' AND day = ?'} ORDER BY position, id',
              variables: [if (day != null) Variable(dayKey(day))],
            )
            .get())
      Task(Map.unmodifiable(row.data)),
  ];

  Future<List<TaskSeries>> _series() async => db.schemaVersion < 10
      ? []
      : [
          for (final row in await db.customSelect(
            '''SELECT * FROM task_series_versions AS version
                      ORDER BY (SELECT MIN(rowid) FROM task_series_versions
                        WHERE series_id = version.series_id), effective_day, id''',
          ).get())
            TaskSeries(Map.unmodifiable(row.data)),
        ];

  Future<TaskPlan> read() async =>
      TaskPlan(await _tasks(), series: await _series());

  Future<List<Task>> _on(DateTime day) async =>
      TaskPlan(await _tasks(day), series: await _series()).on(day);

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
      for (final offset in [-1, 0, 1]) ...await _on(localDay(day, offset)),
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
      (await _on(day)).where((task) => ids.contains(task.id)).toList();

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
    final tasks = (await _on(day))
      ..sort((a, b) => a.position.compareTo(b.position));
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

  Future<String?> saveSpan(
    DateSpan span,
    TaskDraft draft, {
    Set<DatedConflict> accepted = const {},
    Set<DateTime> skipped = const {},
    bool Function()? cancelled,
    void Function(int)? progress,
  }) => _change('add', () async {
    if (span.end.isBefore(span.start)) {
      throw ArgumentError('Invalid date range');
    }
    final fields = _fields(draft);
    Iterable<DateTime> dates() sync* {
      for (
        var day = span.start;
        !day.isAfter(span.end);
        day = localDay(day, 1)
      ) {
        yield day;
      }
    }

    final plan = await read();
    await _verifyBatch(
      draft,
      dates(),
      plan,
      span.end,
      bounded: true,
      accepted: accepted,
      skipped: skipped,
      cancelled: cancelled,
      progress: progress,
    );
    final changes = <(Task?, Task)>[];
    for (final day in dates()) {
      if (skipped.contains(day)) continue;
      if (cancelled?.call() == true) throw const ScheduleCheckCancelled();
      final position =
          plan.days[day]?.fold(
            -1,
            (max, task) => task.position > max ? task.position : max,
          ) ??
          -1;
      changes.add((null, _new(day, position + 1, fields)));
      if (changes.length % 256 == 0) await Future<void>.delayed(Duration.zero);
    }
    return changes;
  }, cancelled: cancelled);

  Future<String?> deleteOccurrences(Iterable<Task> tasks) =>
      _change('delete', () async {
        final planned = await read();
        final selected = {for (final task in tasks) (task.day, task.id)};
        return [
          for (final (day, id) in selected)
            if (planned.on(day).where((item) => item.id == id).firstOrNull
                case final task?)
              (task, task.change({'deleted': 1})),
        ];
      });

  Future<String?> saveSeries(
    RepeatRule? rule,
    TaskDraft? draft, {
    String? seriesId,
    DateTime? effective,
    Set<DatedConflict> accepted = const {},
    Set<DateTime> skipped = const {},
    bool Function()? cancelled,
    void Function(int)? progress,
  }) {
    final versions = <(TaskSeries?, TaskSeries)>[];
    return _change(
      rule == null ? 'series.stop' : 'series.save',
      () async {
        final anchor = effective ?? rule?.start;
        if (anchor == null || (seriesId != null && anchor.isBefore(today))) {
          throw ArgumentError('Invalid effective date');
        }
        final plan = await read();
        final id = seriesId ?? newRecordId();
        final originals = plan.series
            .where((item) => item.id == id && !item.deleted)
            .toList();
        if (seriesId != null && originals.isEmpty) return [];
        final changes = <(Task?, Task)>[];
        for (final version in originals) {
          if (!version.from.isBefore(anchor)) {
            versions.add((version, version.change({'deleted': 1})));
          } else if (version.until == null || version.until!.isAfter(anchor)) {
            versions.add((
              version,
              version.change({'until_day': dayKey(anchor)}),
            ));
          }
        }
        if (rule == null) return changes;
        if (!rule.valid || rule.bounded && rule.last == null || draft == null) {
          throw ArgumentError('Invalid repeat rule');
        }
        final version = TaskSeries({
          'id': newRecordId(),
          'series_id': id,
          'effective_day': dayKey(anchor),
          'until_day': null,
          'rule_json': jsonEncode(rule.toJson()),
          'task_json': jsonEncode(_fields(draft)),
          'deleted': 0,
          'revision': '',
        });
        if (version.next(anchor) == null) {
          throw ArgumentError('The schedule has no occurrences.');
        }
        final baseline = today.isAfter(anchor) ? today : anchor;
        final checkedThrough = rule.last ?? localDay(baseline, 29);
        final existing = {
          for (final row in await _tasks())
            if (row.seriesId == id) row.day: row,
        };
        await _verifyBatch(
          draft,
          _occurrenceDates(
            version,
            rule.bounded ? anchor : baseline,
            checkedThrough,
          ),
          plan,
          checkedThrough,
          bounded: rule.bounded,
          exclude: (day, candidate) =>
              candidate.seriesId == id &&
              !candidate.day.isBefore(anchor) &&
              !candidate.done,
          omit: (day) =>
              existing[day]?.done == true || existing[day]?.deleted == true,
          accepted: accepted,
          skipped: skipped,
          cancelled: cancelled,
          progress: progress,
        );
        for (final date in skipped.where(version.covers)) {
          final before = existing[date];
          if (before?.done == true || before?.deleted == true) continue;
          changes.add((
            before,
            version.occurrence(date).change({'deleted': 1}),
          ));
        }
        for (final previous in existing.values) {
          if (previous.day.isBefore(anchor) ||
              previous.done ||
              previous.deleted ||
              skipped.contains(previous.day) ||
              !version.covers(previous.day)) {
            continue;
          }
          changes.add((previous, previous.change(version.fields)));
        }
        versions.add((null, version));
        return changes;
      },
      versions: versions,
      cancelled: cancelled,
    );
  }

  Iterable<DateTime> _occurrenceDates(
    TaskSeries series,
    DateTime first,
    DateTime last,
  ) sync* {
    for (
      var day = series.next(first);
      day != null && !day.isAfter(last);
      day = series.next(localDay(day, 1))
    ) {
      yield day;
    }
  }

  Future<void> _verifyBatch(
    TaskDraft draft,
    Iterable<DateTime> dates,
    TaskPlan plan,
    DateTime through, {
    required bool bounded,
    bool Function(DateTime, Task)? exclude,
    bool Function(DateTime)? omit,
    Set<DatedConflict> accepted = const {},
    Set<DateTime> skipped = const {},
    bool Function()? cancelled,
    void Function(int)? progress,
  }) async {
    final conflicts = <DatedConflict>{};
    var proposed = 0, examined = 0;
    for (final day in dates) {
      if (++examined % 128 == 0) {
        progress?.call(examined);
        await Future<void>.delayed(Duration.zero);
      }
      if (cancelled?.call() == true) throw const ScheduleCheckCancelled();
      if (skipped.contains(day) || omit?.call(day) == true) continue;
      proposed++;
      if (draft.startMinute == null) continue;
      final nearby = [
        for (final offset in [-1, 0, 1])
          for (final task in plan.on(localDay(day, offset)))
            if (exclude?.call(day, task) != true) task,
      ];
      for (final match in conflictsFor(day, draft, nearby)) {
        final conflict = (proposed: day, existing: match);
        if (!accepted.contains(conflict)) conflicts.add(conflict);
      }
    }
    if (cancelled?.call() == true) throw const ScheduleCheckCancelled();
    if (bounded && proposed == 0 && skipped.isNotEmpty) {
      throw ArgumentError('The schedule has no remaining occurrences.');
    }
    if (conflicts.isNotEmpty) {
      throw ScheduleBatchWarning(conflicts, proposed, through, bounded);
    }
  }

  Future<bool> undo(String operation) async {
    final versions = <(TaskSeries?, TaskSeries)>[];
    final result = await _change(
      'undo',
      () async {
        final rows = await db
            .customSelect(
              """SELECT before_json, after_json, tasks.revision
           FROM task_events JOIN tasks ON task_events.task_id = tasks.id
           JOIN sync_outbox ON operation_id = sync_outbox.id
           WHERE operation_id = ? AND sync_outbox.kind NOT IN ('move', 'copy')""",
              variables: [Variable(operation)],
            )
            .get();
        if (rows.any((row) => row.read<String>('revision') != operation)) {
          return [];
        }
        if (db.schemaVersion >= 10) {
          final seriesRows = await db
              .customSelect(
                """SELECT before_json, after_json, task_series_versions.revision
             FROM task_series_events JOIN task_series_versions ON version_id = task_series_versions.id
             WHERE operation_id = ?""",
                variables: [Variable(operation)],
              )
              .get();
          if (seriesRows.any(
            (row) => row.read<String>('revision') != operation,
          )) {
            return [];
          }
          final restore = <(TaskSeries, TaskSeries)>[];
          for (final row in seriesRows) {
            final after = TaskSeries(
              _decode(row.read<String>('after_json'))!.data,
            );
            final before = _decode(row.readNullable<String>('before_json'));
            restore.add((
              after,
              before == null
                  ? after.change({'deleted': 1})
                  : TaskSeries(before.data),
            ));
          }
          if (restore.isNotEmpty) {
            final laterEdits = await db
                .customSelect(
                  """SELECT DISTINCT tasks.day FROM tasks
                JOIN task_events ON task_events.task_id = tasks.id
                JOIN sync_outbox ON sync_outbox.id = task_events.operation_id
                WHERE tasks.series_id = ?
                  AND sync_outbox.rowid > (SELECT rowid FROM sync_outbox WHERE id = ?)""",
                  variables: [
                    Variable(restore.first.$1.id),
                    Variable(operation),
                  ],
                )
                .get();
            for (final row in laterEdits) {
              final day = DateTime.parse(row.read<String>('day'));
              if (restore.any(
                (pair) => pair.$1.covers(day) != pair.$2.covers(day),
              )) {
                return [];
              }
            }
          }
          versions.addAll(restore);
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
      },
      undoes: operation,
      versions: versions,
    );
    return result != null;
  }

  Future<void> _upsert(String table, Map<String, Object?> data) {
    final columns = data.keys.toList();
    return db.customStatement(
      'INSERT INTO $table (${columns.join(', ')}) '
      'VALUES (${List.filled(columns.length, '?').join(', ')}) '
      'ON CONFLICT(id) DO UPDATE SET '
      '${columns.where((name) => name != 'id').map((name) => '$name = excluded.$name').join(', ')}',
      columns.map((column) => data[column]).toList(),
    );
  }

  Future<String?> _change(
    String kind,
    Future<List<(Task?, Task)>> Function() changes, {
    String? undoes,
    List<(TaskSeries?, TaskSeries)> versions = const [],
    bool Function()? cancelled,
  }) async {
    final operation = await db.transaction(() async {
      final entries = await changes();
      if (cancelled?.call() == true) throw const ScheduleCheckCancelled();
      if (entries.isEmpty && versions.isEmpty) return null;
      final id = newRecordId();
      final now = _clock().toUtc().toIso8601String();
      await db.customStatement(
        'INSERT INTO sync_outbox(id, kind, occurred_at, undoes) VALUES (?, ?, ?, ?)',
        [id, kind, now, undoes],
      );
      for (final (before, next) in versions) {
        final after = next.change({'revision': id});
        await _upsert('task_series_versions', after.data);
        await db.customStatement(
          'INSERT INTO task_series_events VALUES (?, ?, ?, ?)',
          [
            id,
            after.version,
            before == null ? null : jsonEncode(before.data),
            jsonEncode(after.data),
          ],
        );
      }
      for (final (before, next) in entries) {
        if (cancelled?.call() == true) throw const ScheduleCheckCancelled();
        final after = next.change({
          'created_at': next.data['created_at'] ?? now,
          'updated_at': now,
          'revision': id,
        });
        await _upsert('tasks', after.data);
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
