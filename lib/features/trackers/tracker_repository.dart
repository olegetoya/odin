import 'package:flutter/foundation.dart' show listEquals;

import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/day.dart';
import '../../core/persistence/database.dart';
import '../../core/persistence/local_changes.dart';
import '../../core/record_id.dart';
import '../goals/goal_repository.dart';
import '../insights/analytics_config.dart';
import 'tracker.dart';

enum _Entity {
  tracker('trackers'),
  goal('tracker_goal_versions'),
  entry('tracker_entries'),
  rest('rest_days'),
  illness('sickness_periods');

  const _Entity(this.table);
  final String table;
}

typedef _Row = Map<String, Object?>;

class _Change {
  const _Change(this.entity, this.before, this.after);
  final _Entity entity;
  final _Row? before;
  final _Row after;
}

class TrackerRepository {
  TrackerRepository(this.db, {DateTime Function()? clock, this.deviceTick})
    : _clock = clock ?? DateTime.now,
      _useProcessClock = clock == null;

  final OdinDatabase db;
  final DateTime Function() _clock;
  final Future<({String id, int milliseconds})?> Function()? deviceTick;
  final bool _useProcessClock;
  final _processClock = Stopwatch()..start();
  final _processId = newRecordId();
  final _anchors = <String, ({int elapsed, int tick})>{};
  static const _maxSessionMs = 31 * 86400000;
  static const _minuteMs = 60000;
  static const _dayMs = 1440 * _minuteMs;

  Stream<TrackerSnapshot> watch() => db.watchLocal('trackers', read);

  Future<List<_Row>> _rows(
    _Entity entity, [
    String filter = 'deleted = 0',
    List<Variable> variables = const [],
  ]) async => [
    for (final row
        in await db
            .customSelect(
              'SELECT * FROM ${entity.table} WHERE $filter',
              variables: variables,
            )
            .get())
      row.data,
  ];

  Future<_Row?> _one(
    _Entity entity,
    String filter,
    List<Variable> variables,
  ) async => (await _rows(entity, filter, variables)).firstOrNull;

  DateTime _date(_Row row, String name) => DateTime.parse(row[name] as String);
  DateTime? _optionalDate(_Row row, String name) =>
      row[name] == null ? null : _date(row, name);
  _Row? _decodeRow(Object? value) => value == null
      ? null
      : jsonDecode(value as String) as Map<String, Object?>;

  Future<TrackerSnapshot> read() => db.transaction(() async {
    final trackers = await _rows(
      _Entity.tracker,
      'deleted = 0 ORDER BY position, id',
    );
    final versions = await _rows(
      _Entity.goal,
      'deleted = 0 ORDER BY effective_day',
    );
    final entries = <String, Map<DateTime, TrackerEntry>>{};
    final goals = <String, List<TrackerGoal>>{};
    final carry = <String>{};
    for (final row in await _rows(
      _Entity.entry,
      db.schemaVersion >= 17
          ? 'deleted = 0 OR duration_carry_ms > 0'
          : 'deleted = 0',
    )) {
      final trackerId = row['tracker_id'] as String;
      if ((row['duration_carry_ms'] as int? ?? 0) > 0) carry.add(trackerId);
      if (row['deleted'] != 0) continue;
      entries.putIfAbsent(trackerId, () => {})[_date(
        row,
        'day',
      )] = TrackerEntry(
        row['value_json'] == null
            ? null
            : jsonDecode(row['value_json'] as String),
      );
    }
    for (final row in versions) {
      goals
          .putIfAbsent(row['tracker_id'] as String, () => [])
          .add(
            TrackerGoal(
              _date(row, 'effective_day'),
              row['target'] as int,
              row['completion_xp'] as int,
              row['weekly_xp'] as int,
              row['limit_value'] as num?,
            ),
          );
    }
    final sessions = db.schemaVersion < 17
        ? <QueryRow>[]
        : await db.customSelect('SELECT * FROM duration_sessions').get();
    final running = <String, DurationSession>{};
    for (final row in sessions) {
      final session = _session(row.data);
      if (!_anchors.containsKey(session.id)) await _anchor(row.data);
      running[row.read<String>('tracker_id')] = session;
    }
    return TrackerSnapshot(
      trackers: trackers.map(_tracker).toList(growable: false),
      entries: entries,
      goals: goals,
      durationSessions: running,
      durationCarry: carry,
      legacyProtection: {
        if (db.schemaVersion >= 9)
          for (final row
              in await db
                  .customSelect('SELECT day FROM legacy_habit_protection')
                  .get())
            DateTime.parse(row.read<String>('day')),
      },
      illness: [
        for (final row in await _rows(_Entity.illness))
          IllnessPeriod(
            _date(row, 'start_day'),
            _optionalDate(row, 'end_day'),
            row['reason'] as String?,
            _optionalDate(row, 'legacy_before'),
          ),
      ],
    );
  });

  Tracker _tracker(_Row row) => Tracker(
    id: row['id'] as String,
    title: row['title'] as String,
    kind: TrackerKind.values.byName(row['kind'] as String),
    icon: TrackerIcon.fromId(row['icon']),
    unit: TrackerUnit.values.byName(row['unit'] as String),
    start: _date(row, 'start_day'),
    archived: _optionalDate(row, 'archived_day'),
    archiveGaps: [
      for (final item
          in jsonDecode(row['archive_gaps'] as String? ?? '[]') as List)
        (
          archived: DateTime.parse(item[0] as String),
          restored: DateTime.parse(item[1] as String),
        ),
    ],
    revision: row['revision'] as String,
  );

  void _validate(TrackerDraft draft) {
    if (draft.title.trim().isEmpty ||
        !draft.kind.units.contains(draft.unit) ||
        draft.start.year < 1 ||
        draft.start.year > 9999 ||
        (draft.kind == TrackerKind.weekly &&
            (draft.target < 1 || draft.target > 7)) ||
        (draft.kind.habit && (draft.completionXp < 0 || draft.weeklyXp < 0)) ||
        (draft.kind == TrackerKind.limit &&
            (draft.limit == null ||
                !draft.kind.accepts(draft.limit, draft.unit)))) {
      throw ArgumentError('Invalid tracker settings');
    }
  }

  _Row _goalValues(TrackerDraft draft) => {
    'target': draft.kind == TrackerKind.weekly ? draft.target : 1,
    'completion_xp': draft.kind.habit ? draft.completionXp : 0,
    'weekly_xp': draft.kind == TrackerKind.weekly ? draft.weeklyXp : 0,
    'limit_value': draft.kind == TrackerKind.limit ? draft.limit : null,
  };

  Future<String?> create(TrackerDraft draft) => _commit('create', (
    today,
  ) async {
    _validate(draft);
    final id = newRecordId();
    final start = dayKey(draft.start);
    final next = await db
        .customSelect(
          'SELECT COALESCE(MAX(position), -1) + 1 AS position FROM trackers',
        )
        .getSingle();
    return [
      _Change(_Entity.tracker, null, {
        'id': id,
        'title': draft.title.trim(),
        'kind': draft.kind.name,
        'icon': draft.icon.name,
        'unit': draft.unit.name,
        'start_day': start,
        'archived_day': null,
        'position': next.read<int>('position'),
      }),
      if (draft.kind.habit || draft.kind == TrackerKind.limit)
        _Change(_Entity.goal, null, {
          'id': newRecordId(),
          'tracker_id': id,
          'effective_day': start,
          ..._goalValues(draft),
        }),
    ];
  });

  Future<_Row?> _trackerRow(String id) =>
      _one(_Entity.tracker, 'id = ? AND deleted = 0', [Variable(id)]);

  Future<String?> edit(
    String id,
    TrackerDraft draft, {
    ({num? value})? expectedLimit,
  }) => _commit('edit', (today) async {
    _validate(draft);
    final row = await _trackerRow(id);
    if (row == null || row['archived_day'] != null) return [];
    final tracker = _tracker(row);
    if (draft.kind != tracker.kind ||
        draft.unit != tracker.unit ||
        localDay(draft.start) != tracker.start) {
      throw ArgumentError('Tracker type, unit and start date are fixed');
    }
    final changes = <_Change>[
      if (tracker.title != draft.title.trim() || tracker.icon != draft.icon)
        _Change(_Entity.tracker, row, {
          ...row,
          'title': draft.title.trim(),
          'icon': draft.icon.name,
        }),
    ];
    if (!tracker.kind.habit && tracker.kind != TrackerKind.limit) {
      return changes;
    }
    final versions = await _rows(
      _Entity.goal,
      'tracker_id = ? ORDER BY effective_day',
      [Variable(id)],
    );
    final active = versions.where((row) => row['deleted'] == 0).toList();
    _Row? at(String day) => active.reversed
        .where((row) => (row['effective_day'] as String).compareTo(day) <= 0)
        .firstOrNull;
    final currentDay = dayKey(trackerSettingsDay(tracker, today));
    final current = at(currentDay);
    if (expectedLimit != null &&
        current?['limit_value'] != expectedLimit.value) {
      throw StateError('The daily limit changed before saving.');
    }
    final values = _goalValues(draft);
    final effectiveDays = {
      for (final (setting, field) in switch (tracker.kind) {
        TrackerKind.weekly => [
          (TrackerSetting.target, 'target'),
          (TrackerSetting.weeklyXp, 'weekly_xp'),
          (TrackerSetting.completionXp, 'completion_xp'),
        ],
        TrackerKind.daily => [(TrackerSetting.completionXp, 'completion_xp')],
        _ => [(TrackerSetting.limit, 'limit_value')],
      })
        if (draft.editedSettings?.contains(setting) ??
            (values[field] != current?[field]))
          field: field == 'target' || field == 'weekly_xp'
              ? dayKey(trackerSettingsDay(tracker, today, weekly: true))
              : currentDay,
    };
    if (effectiveDays.isEmpty) return changes;
    final byDay = {for (final row in versions) row['effective_day']: row};
    for (final day in {
      ...effectiveDays.values,
      for (final row in active) row['effective_day'] as String,
    }) {
      final updates = {
        for (final entry in effectiveDays.entries)
          if (day.compareTo(entry.value) >= 0) entry.key: values[entry.key],
      };
      if (updates.isEmpty) continue;
      final prior = byDay[day];
      final inherited = at(day);
      if (updates.entries.every((e) => inherited?[e.key] == e.value)) {
        continue;
      }
      changes.add(
        _Change(_Entity.goal, prior, {
          'id': prior?['id'] ?? newRecordId(),
          'tracker_id': id,
          'effective_day': day,
          ...values,
          if (inherited != null)
            for (final key in values.keys) key: inherited[key],
          ...updates,
        }),
      );
    }
    return changes;
  });

  Future<String?> archive(String id) => _commit('archive', (today) async {
    final row = await _trackerRow(id);
    if (row == null || row['archived_day'] != null) return [];
    if (await _running(id) != null) {
      throw StateError('Stop the stopwatch first.');
    }
    return [
      _Change(_Entity.tracker, row, {...row, 'archived_day': dayKey(today)}),
    ];
  });

  Future<String?> restore(String id) => _commit('restore', (today) async {
    final row = await _trackerRow(id);
    final archived = row?['archived_day'];
    if (row == null || archived == null) return [];
    final gaps = jsonDecode(row['archive_gaps'] as String) as List;
    return [
      _Change(_Entity.tracker, row, {
        ...row,
        'archived_day': null,
        'archive_gaps': jsonEncode([
          ...gaps,
          [archived, dayKey(today)],
        ]),
      }),
    ];
  });

  Future<List<String>> deletionConsequences(Tracker tracker) async {
    final config = AnalyticsConfig(db);
    final source = 'tracker:${tracker.id}';
    final pins = await config.pins();
    String pinned(String id) =>
        pins.any((pin) => pin.definitionId == id) ? ' (pinned on Today)' : '';
    final entries = await db
        .customSelect(
          'SELECT COUNT(*) AS count FROM tracker_entries WHERE tracker_id = ? AND deleted = 0',
          variables: [Variable(tracker.id)],
        )
        .getSingle();
    final count = entries.read<int>('count');
    return [
      if (count > 0)
        '${count == 1 ? '1 historical entry' : '$count historical entries'} will be deleted.',
      for (final definition in await config.definitions())
        if (definition.referencesTracker(tracker.id))
          '${definition.title.isEmpty ? '${tracker.title} \u00b7 ${definition.view.label}' : definition.title}${pinned(definition.id)}: '
              '${definition.withoutTracker(tracker.id) == null ? 'widget deleted' : 'tracker removed from widget'}',
      for (final goal in await GoalRepository(db).read())
        if (goal.sourceId == source)
          '${goal.title.isEmpty ? '${tracker.title} goal' : goal.title}${pinned(goal.id)}: '
              '${goal.archived && goal.finalResult != null ? 'archived result kept' : 'goal deleted'}',
      if (pins.any((pin) => pin.trackerId == tracker.id))
        'Cards pinned directly from this tracker will be removed.',
    ];
  }

  Future<bool> delete(
    String id, {
    required bool archived,
    List<String>? confirmedConsequences,
  }) async {
    final analytics = AnalyticsConfig(db);
    final goals = GoalRepository(db);
    final deleted = await db.transaction(() async {
      final row = await _trackerRow(id);
      if (row == null || (row['archived_day'] != null) != archived) {
        return false;
      }
      if (await _running(id) != null) return false;
      final tracker = _tracker(row);
      if (confirmedConsequences != null) {
        final current = await deletionConsequences(tracker);
        if (!listEquals(current, confirmedConsequences)) return false;
      } else if (!archived && (await read()).wasUsed(tracker)) {
        return false;
      }

      final remove = <String>{};
      for (final widget in await analytics.definitions()) {
        final next = widget.withoutTracker(id);
        if (next == null) {
          remove.add(widget.id);
        } else if (!identical(next, widget)) {
          await analytics.putDefinition(next);
        }
      }
      if (remove.isNotEmpty) await analytics.deleteWidgets(remove);
      await analytics.savePins([
        for (final pin in await analytics.pins())
          if (pin.trackerId != id) pin,
      ]);
      await goals.removeTrackerSource('tracker:$id');
      await _purgeHistory(id);
      for (final table in ['tracker_entries', 'tracker_goal_versions']) {
        await db.customStatement('DELETE FROM $table WHERE tracker_id = ?', [
          id,
        ]);
      }
      await db.customStatement('DELETE FROM trackers WHERE id = ?', [id]);
      return true;
    });
    if (deleted) {
      db.notifyUpdates({const TableUpdate('trackers')});
      goals.changes.value++;
      analytics.notifyPinsChanged();
    }
    return deleted;
  }

  Future<void> _purgeHistory(String id) async {
    const filter = r"""
      (entity = 'tracker' AND record_id = ?)
      OR (entity IN ('entry', 'goal') AND
          (json_extract(before_json, '$.tracker_id') = ? OR
           json_extract(after_json, '$.tracker_id') = ?))
      """;
    final operations = await db
        .customSelect(
          'SELECT DISTINCT operation_id FROM tracker_events WHERE $filter',
          variables: [Variable(id), Variable(id), Variable(id)],
        )
        .get();
    await db.customStatement('DELETE FROM tracker_events WHERE $filter', [
      id,
      id,
      id,
    ]);
    for (final operation in operations) {
      final key = operation.read<String>('operation_id');
      await db.customStatement(
        'DELETE FROM sync_outbox WHERE id = ? AND '
        'NOT EXISTS (SELECT 1 FROM tracker_events WHERE operation_id = ?)',
        [key, key],
      );
      await db.customStatement(
        'UPDATE sync_outbox SET undoes = NULL WHERE undoes = ? AND '
        'NOT EXISTS (SELECT 1 FROM sync_outbox WHERE id = ?)',
        [key, key],
      );
    }
  }

  Future<String?> reorder(String id, int index) => _reorder((active) {
    final original = active.indexWhere((row) => row['id'] == id);
    if (original >= 0) {
      final row = active.removeAt(original);
      active.insert(index.clamp(0, active.length), row);
    }
    return active;
  });

  Future<List<String>> defaultActiveOrder() async => [
    for (final row
        in await db
            .customSelect(
              'SELECT id FROM trackers WHERE deleted = 0 AND archived_day IS NULL ORDER BY rowid',
            )
            .get())
      row.read<String>('id'),
  ];

  Future<String?> reorderActive(List<String> ids) => _reorder((active) {
    final byId = {for (final row in active) row['id']: row};
    final orderedIds = ids.toSet().where(byId.containsKey).toList();
    final selected = orderedIds.toSet();
    var index = 0;
    return [
      for (final row in active)
        selected.contains(row['id']) ? byId[orderedIds[index++]]! : row,
    ];
  });

  Future<String?> _reorder(
    List<Map<String, Object?>> Function(List<Map<String, Object?>>) order,
  ) => _commit('reorder', (_) async {
    final active = await _rows(
      _Entity.tracker,
      'deleted = 0 AND archived_day IS NULL ORDER BY position, id',
    );
    final positions = active.map((row) => row['position']).toList();
    return [
      for (final (i, row) in order(active).indexed)
        if (row['position'] != positions[i])
          _Change(_Entity.tracker, row, {...row, 'position': positions[i]}),
    ];
  });

  Future<String?> setValue(String id, DateTime day, Object? value) =>
      _updateEntry(id, day, (_) => value);

  Future<_Row?> _running(String trackerId) async => db.schemaVersion < 17
      ? null
      : (await db
                .customSelect(
                  'SELECT * FROM duration_sessions WHERE tracker_id = ?',
                  variables: [Variable(trackerId)],
                )
                .getSingleOrNull())
            ?.data;

  DurationSession _session(_Row row) => DurationSession(
    row['id'] as String,
    DateTime.fromMillisecondsSinceEpoch(
      row['started_utc_ms'] as int,
      isUtc: true,
    ),
  );

  Future<({String id, int milliseconds})> _tick() async =>
      await deviceTick?.call() ??
      (
        id: _processId,
        milliseconds: _useProcessClock
            ? _processClock.elapsedMilliseconds
            : _clock().millisecondsSinceEpoch,
      );

  Future<int> _anchor(_Row row) async {
    final tick = await _tick();
    final session = _session(row);
    final previous = _anchors[session.id];
    final elapsed = tick.id == row['clock_id']
        ? tick.milliseconds - (row['started_tick_ms'] as int)
        : previous != null
        ? previous.elapsed + _processClock.elapsedMilliseconds - previous.tick
        : _clock().millisecondsSinceEpoch -
              session.startedUtc.millisecondsSinceEpoch;
    _anchors[session.id] = (
      elapsed: elapsed,
      tick: _processClock.elapsedMilliseconds,
    );
    return elapsed;
  }

  Duration elapsedDuration(DurationSession session) {
    final anchor = _anchors[session.id];
    final elapsed = anchor == null || (!_useProcessClock && deviceTick == null)
        ? _clock().millisecondsSinceEpoch -
              session.startedUtc.millisecondsSinceEpoch
        : anchor.elapsed + _processClock.elapsedMilliseconds - anchor.tick;
    return Duration(
      milliseconds: elapsed < 0 || elapsed > _maxSessionMs ? 0 : elapsed,
    );
  }

  Future<void> refreshDurationClock(String id, DurationSession session) async {
    final row = await _running(id);
    if (row?['id'] == session.id) await _anchor(row!);
  }

  Future<void> startDuration(String id, DateTime day) async {
    final started = await db.transaction(() async {
      final now = _clock();
      final date = localDay(now);
      if (localDay(day) != date || await _running(id) != null) return false;
      final row = await _trackerRow(id);
      if (row == null) return false;
      final tracker = _tracker(row);
      if (tracker.kind != TrackerKind.duration ||
          tracker.archived != null ||
          !tracker.covers(date)) {
        return false;
      }
      final tick = await _tick();
      await db.customStatement(
        'INSERT INTO duration_sessions VALUES (?, ?, ?, ?, ?)',
        [
          id,
          newRecordId(),
          now.millisecondsSinceEpoch,
          tick.id,
          tick.milliseconds,
        ],
      );
      return true;
    });
    if (started) db.notifyUpdates({const TableUpdate('trackers')});
  }

  Future<({String? operation, bool capped, bool clockAdjusted})> stopDuration(
    String id,
    DurationSession session,
  ) async {
    var stopped = false, capped = false, clockAdjusted = false;
    final operation = await _commit('stopwatch', (_) async {
      final row = await _running(id);
      // A stale Stop must never stop a subsequent session.
      if (row?['id'] != session.id) return [];
      final tracker = _tracker((await _trackerRow(id))!);
      final persisted = _session(row!);
      final elapsed = await _anchor(row);
      final today = this.today;
      final changes = <_Change>[];
      if (elapsed < 0 || elapsed > _maxSessionMs) {
        clockAdjusted = true;
      } else {
        var cursor = persisted.startedUtc;
        final end = cursor.add(Duration(milliseconds: elapsed));
        while (cursor.isBefore(end)) {
          final day = localDay(cursor.toLocal());
          final midnight = localDay(day, 1).toUtc();
          final through = midnight.isBefore(end) ? midnight : end;
          if (day.isAfter(today)) {
            clockAdjusted = true;
          } else if (tracker.covers(day)) {
            final prior = await _one(
              _Entity.entry,
              'tracker_id = ? AND day = ?',
              [Variable(id), Variable(dayKey(day))],
            );
            final encoded = prior != null && prior['deleted'] == 0
                ? prior['value_json'] as String?
                : null;
            final minutes = encoded == null ? null : jsonDecode(encoded) as int;
            final carry = prior?['duration_carry_ms'] as int? ?? 0;
            final total =
                (minutes ?? 0) * _minuteMs +
                carry +
                through.difference(cursor).inMilliseconds;
            capped |= total > _dayMs;
            final bounded = total.clamp(0, _dayMs);
            final remainder = bounded % _minuteMs;
            final next = bounded >= _minuteMs ? bounded ~/ _minuteMs : minutes;
            if (next != minutes || remainder != carry) {
              changes.add(
                _Change(_Entity.entry, prior, {
                  'id': prior?['id'] ?? newRecordId(),
                  'tracker_id': id,
                  'day': dayKey(day),
                  'value_json': next == null ? null : jsonEncode(next),
                  'deleted': next == null ? 1 : 0,
                  'duration_carry_ms': remainder,
                }),
              );
            }
          }
          cursor = through;
        }
      }
      await db.customStatement('DELETE FROM duration_sessions WHERE id = ?', [
        session.id,
      ]);
      stopped = true;
      return changes;
    });
    if (stopped) {
      _anchors.remove(session.id);
      if (operation == null) db.notifyUpdates({const TableUpdate('trackers')});
    }
    return (operation: operation, capped: capped, clockAdjusted: clockAdjusted);
  }

  Future<String?> toggle(String id, DateTime day) => _updateEntry(
    id,
    day,
    (old) => old == true ? null : true,
    checkable: true,
  );

  Future<String?> toggleHabit(
    String id,
    DateTime day,
    void Function() onCompleted,
  ) async {
    var completed = false;
    final operation = await _updateEntry(id, day, (old) {
      completed = old != true;
      return completed ? true : null;
    }, checkable: true);
    if (operation != null && completed) onCompleted();
    return operation;
  }

  Future<String?> increment(String id, DateTime day, int delta) => _updateEntry(
    id,
    day,
    (old) {
      final value = old as num? ?? 0;
      if (value is int && delta > 0 && value > 0x7fffffffffffffff - delta) {
        return old;
      }
      final next = value + delta;
      return next < 0 ? 0 : next;
    },
    adjusting: true,
    decreasing: delta < 0,
  );

  Future<String?> _updateEntry(
    String id,
    DateTime day,
    Object? Function(Object?) change, {
    bool adjusting = false,
    bool decreasing = false,
    bool checkable = false,
  }) => _commit('entry', (today) async {
    final row = await _trackerRow(id);
    if (row == null) return [];
    final tracker = _tracker(row);
    final date = localDay(day);
    if (!tracker.covers(date) ||
        date.isAfter(today) ||
        (checkable && !tracker.kind.checkable) ||
        (adjusting &&
            tracker.kind != TrackerKind.counter &&
            tracker.kind != TrackerKind.limit)) {
      return [];
    }
    if (tracker.kind == TrackerKind.duration && await _running(id) != null) {
      throw StateError('Stop the stopwatch before setting the duration.');
    }
    final prior = await _one(_Entity.entry, 'tracker_id = ? AND day = ?', [
      Variable(id),
      Variable(dayKey(date)),
    ]);
    final oldValue = prior != null && prior['deleted'] == 0
        ? prior['value_json'] as String?
        : null;
    final old = oldValue == null ? null : jsonDecode(oldValue);
    if (decreasing && old == null && tracker.kind == TrackerKind.counter) {
      return [];
    }
    final value = switch (change(old)) {
      final String text when text.trim().isEmpty => null,
      final String text => text.trim(),
      final value => value,
    };
    if (!tracker.kind.accepts(value, tracker.unit)) {
      throw ArgumentError('Invalid tracker value');
    }
    final encoded = value == null ? null : jsonEncode(value);
    final duration = tracker.kind == TrackerKind.duration;
    if (value == old && (prior?['duration_carry_ms'] ?? 0) == 0) return [];
    return [
      _Change(_Entity.entry, prior, {
        'id': prior?['id'] ?? newRecordId(),
        'tracker_id': id,
        'day': dayKey(date),
        'value_json': encoded,
        'deleted': encoded == null ? 1 : 0,
        if (duration && db.schemaVersion >= 17) 'duration_carry_ms': 0,
      }),
    ];
  });

  DateTime get today => localDay(_clock());

  Future<List<_Row>> _currentFreezes(DateTime date) async => [
    for (final row in await _rows(
      _Entity.illness,
      'deleted = 0 ORDER BY start_day',
    ))
      if (_optionalDate(row, 'end_day')?.isAfter(date) ?? true) row,
  ];

  _Change _endFreeze(_Row row, DateTime date) => _Change(
    _Entity.illness,
    row,
    _date(row, 'start_day').isBefore(date)
        ? {...row, 'end_day': dayKey(date)}
        : {...row, 'deleted': 1},
  );

  Future<bool> setFreezeEnabled(bool enabled, {bool endActive = false}) async {
    final changed = await db.transaction(() async {
      final current = await _currentFreezes(today);
      if (!enabled && current.isNotEmpty) {
        if (!endActive) return false;
        await _commit(
          'illness',
          (date) async => [
            for (final row in await _currentFreezes(date))
              _endFreeze(row, date),
          ],
        );
      }
      await db.save(freezePreference, enabled ? 1 : 0);
      return true;
    });
    if (changed) db.notifyUpdates({const TableUpdate('local_preferences')});
    return changed;
  }

  Future<String?> setFreeze(bool enabled, {String? reason}) =>
      enabled ? scheduleFreeze(start: today, reason: reason) : endFreeze();

  Future<String?> scheduleFreeze({
    required DateTime start,
    DateTime? through,
    String? reason,
    DateTime? replacing,
  }) => _commit('illness', (date) async {
    final first = localDay(start);
    final last = through == null ? null : localDay(through);
    if (first.isBefore(date) ||
        first.year > 9999 ||
        (last != null && (last.isBefore(first) || last.year > 9999))) {
      throw ArgumentError('Choose a valid date range starting today or later.');
    }
    if (!freezeEnabled(await db.preferences())) {
      throw StateError('Streak Freeze is disabled.');
    }
    final current = await _currentFreezes(date);
    final prior = replacing == null
        ? null
        : current
              .where(
                (row) =>
                    _date(row, 'start_day') == replacing &&
                    replacing.isAfter(date),
              )
              .firstOrNull;
    if (replacing != null && prior == null) {
      throw StateError('The scheduled freeze has already changed or started.');
    }
    final end = last == null ? null : localDay(last, 1);
    for (final row in current) {
      if (identical(row, prior)) continue;
      final otherStart = _date(row, 'start_day');
      final otherEnd = _optionalDate(row, 'end_day');
      if ((end == null || otherStart.isBefore(end)) &&
          (otherEnd == null || first.isBefore(otherEnd))) {
        if (replacing == null &&
            first == date &&
            otherStart == first &&
            otherEnd == end) {
          return [];
        }
        throw StateError('The dates overlap an existing Streak Freeze.');
      }
      if (first.isAfter(date) && otherStart.isAfter(date)) {
        throw StateError('Change the existing scheduled Streak Freeze first.');
      }
    }
    final text = reason?.trim();
    return [
      _Change(_Entity.illness, prior, {
        'id': prior?['id'] ?? newRecordId(),
        'start_day': dayKey(first),
        'end_day': end == null ? null : dayKey(end),
        'reason': text == null || text.isEmpty ? null : text,
      }),
    ];
  });

  Future<String?> endFreeze({DateTime? start, bool scheduled = false}) =>
      _commit('illness', (date) async {
        final row = (await _currentFreezes(date)).where((row) {
          final first = _date(row, 'start_day');
          return (start == null || first == start) &&
              scheduled == first.isAfter(date);
        }).firstOrNull;
        return row == null ? [] : [_endFreeze(row, date)];
      });

  Future<bool> undo(String operation) async =>
      await _commit('undo', (today) async {
        final rows = await db
            .customSelect(
              'SELECT * FROM tracker_events WHERE operation_id = ?',
              variables: [Variable(operation)],
            )
            .get();
        final changes = <_Change>[];
        for (final event in rows) {
          final entity = _Entity.values.byName(event.read<String>('entity'));
          final id = event.read<String>('record_id');
          final current = await _one(entity, 'id = ?', [Variable(id)]);
          if (current == null || current['revision'] != operation) return [];
          if (entity == _Entity.rest) return [];
          if (entity == _Entity.illness) return [];
          final before = _decodeRow(event.data['before_json']);
          if (entity == _Entity.tracker && before == null) {
            if (await _running(id) != null) return [];
            final entry = await _one(_Entity.entry, 'tracker_id = ? LIMIT 1', [
              Variable(id),
            ]);
            final laterGoal = await _one(
              _Entity.goal,
              'tracker_id = ? AND revision != ? AND deleted = 0 LIMIT 1',
              [Variable(id), Variable(operation)],
            );
            if (entry != null || laterGoal != null) return [];
          }
          changes.add(
            _Change(entity, current, {
              ...(before ?? {...current, 'deleted': 1}),
              if (entity == _Entity.entry &&
                  current.containsKey('duration_carry_ms'))
                'duration_carry_ms': before?['duration_carry_ms'] ?? 0,
            }),
          );
        }
        return changes;
      }, undoes: operation) !=
      null;

  Future<String?> _commit(
    String kind,
    Future<List<_Change>> Function(DateTime) build, {
    String? undoes,
  }) async {
    final operation = await db.transaction(() async {
      final now = _clock();
      final changes = await build(localDay(now));
      if (changes.isEmpty) return null;
      final id = newRecordId();
      await db.customStatement(
        'INSERT INTO sync_outbox(id, kind, occurred_at, undoes) VALUES (?, ?, ?, ?)',
        [id, 'tracker.$kind', now.toUtc().toIso8601String(), undoes],
      );
      for (final change in changes) {
        final after = {'deleted': 0, ...change.after, 'revision': id};
        final columns = after.keys.toList();
        await db.customStatement(
          'INSERT INTO ${change.entity.table} (${columns.join(', ')}) '
          'VALUES (${List.filled(columns.length, '?').join(', ')}) '
          'ON CONFLICT(id) DO UPDATE SET '
          '${columns.where((column) => column != 'id').map((column) => '$column = excluded.$column').join(', ')}',
          columns.map((column) => after[column]).toList(),
        );
        await db.customStatement(
          'INSERT INTO tracker_events VALUES (?, ?, ?, ?, ?)',
          [
            id,
            change.entity.name,
            after['id'],
            change.before == null ? null : jsonEncode(change.before),
            jsonEncode(after),
          ],
        );
      }
      return id;
    });
    if (operation != null) db.notifyUpdates({const TableUpdate('trackers')});
    return operation;
  }
}
