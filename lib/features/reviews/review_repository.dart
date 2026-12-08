import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/day.dart';
import '../../core/persistence/database.dart';
import '../../core/record_id.dart';

enum ReviewMood {
  good('Good'),
  average('Average'),
  bad('Bad');

  const ReviewMood(this.label);
  final String label;
}

class DailyRecord {
  const DailyRecord(
    this.day, {
    this.reflection,
    this.fullStarted = false,
    this.mood,
    this.note,
    this.completedAt,
  });
  final DateTime day;
  final String? reflection;
  final bool fullStarted;
  final ReviewMood? mood;
  final String? note;
  final DateTime? completedAt;
}

class WeeklyRecord {
  const WeeklyRecord(
    this.monday, {
    this.wentWell,
    this.improve,
    this.completedAt,
  });
  final DateTime monday;
  final String? wentWell;
  final String? improve;
  final DateTime? completedAt;
}

enum ReviewKind { daily, weekly }

typedef ReviewModeChange = ({ReviewKind kind, DateTime day, bool enabled});

class ReviewHistory {
  const ReviewHistory(this.daily, this.weekly, this.preferences, this.modes);
  final Map<DateTime, DailyRecord> daily;
  final Map<DateTime, WeeklyRecord> weekly;
  final Map<String, int> preferences;

  final List<ReviewModeChange> modes;

  bool enabled(ReviewKind kind, DateTime date) =>
      modes.reversed
          .where(
            (event) => event.kind == kind && !event.day.isAfter(localDay(date)),
          )
          .firstOrNull
          ?.enabled ??
      false;

  DateTime? get firstUse => _preferenceDay('review_first_use');
  DateTime? get welcomeAcknowledged => _preferenceDay('review_welcome_ack');

  DateTime? _preferenceDay(String name) =>
      DateTime.tryParse(preferences[name]?.toString().padLeft(8, '0') ?? '');
}

enum _RecordType {
  daily('daily_reviews', 'day'),
  weekly('weekly_reviews', 'monday');

  const _RecordType(this.table, this.date);
  final String table;
  final String date;
}

class ReviewRepository {
  ReviewRepository(this.db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final OdinDatabase db;
  final DateTime Function() _clock;

  Future<void> observe(DateTime day) => db.customStatement(
    '''INSERT OR IGNORE INTO local_preferences VALUES ('review_first_use', ?)''',
    [_dateNumber(day)],
  );

  Future<void> acknowledgeWelcome(DateTime day) =>
      setPreference('review_welcome_ack', _dateNumber(day));

  int _dateNumber(DateTime date) =>
      date.year * 10000 + date.month * 100 + date.day;

  Future<void> setPreference(String name, int value) async {
    await db.save(name, value);
    db.notifyUpdates({const TableUpdate('local_preferences')});
  }

  Future<void> setMode(ReviewKind kind, bool enabled) async {
    final changed = await db.transaction(() async {
      final day = dayKey(_clock());
      final latest = await db
          .customSelect(
            'SELECT enabled FROM review_modes WHERE kind = ? AND day <= ? '
            'ORDER BY day DESC, id DESC LIMIT 1',
            variables: [Variable(kind.name), Variable(day)],
          )
          .getSingleOrNull();
      if ((latest?.read<int>('enabled') == 1) == enabled) return false;
      await db.customStatement(
        'INSERT INTO review_modes(kind, day, enabled) VALUES (?, ?, ?)',
        [kind.name, day, enabled ? 1 : 0],
      );
      return true;
    });
    if (changed) db.notifyUpdates({const TableUpdate('review_modes')});
  }

  Future<ReviewHistory> read() async => ReviewHistory(
    {
      for (final row
          in await db.customSelect('SELECT * FROM daily_reviews').get())
        DateTime.parse(row.read<String>('day')): DailyRecord(
          DateTime.parse(row.read<String>('day')),
          reflection: row.readNullable<String>('reflection'),
          fullStarted: row.read<int>('full_started') == 1,
          mood: row.data['mood'] == null
              ? null
              : ReviewMood.values.byName(row.read<String>('mood')),
          note: row.readNullable<String>('check_in_note'),
          completedAt: DateTime.tryParse(
            row.readNullable<String>('completed_at') ?? '',
          ),
        ),
    },
    {
      for (final row
          in await db.customSelect('SELECT * FROM weekly_reviews').get())
        DateTime.parse(row.read<String>('monday')): WeeklyRecord(
          DateTime.parse(row.read<String>('monday')),
          wentWell: row.readNullable<String>('went_well'),
          improve: row.readNullable<String>('improve'),
          completedAt: DateTime.tryParse(
            row.readNullable<String>('completed_at') ?? '',
          ),
        ),
    },
    await db.preferences(),
    [
      for (final row
          in await db
              .customSelect(
                'SELECT kind, day, enabled FROM review_modes ORDER BY day, id',
              )
              .get())
        (
          kind: ReviewKind.values.byName(row.read<String>('kind')),
          day: DateTime.parse(row.read<String>('day')),
          enabled: row.read<int>('enabled') == 1,
        ),
    ],
  );

  Future<void> startDaily(DateTime day) =>
      _update(_RecordType.daily, day, 'draft', {'full_started': 1});

  Future<void> reflect(DateTime day, String text) => _update(
    _RecordType.daily,
    day,
    'reflection',
    {'reflection': _optionalText(text)},
  );

  Future<void> checkIn(DateTime day, ReviewMood mood) =>
      _update(_RecordType.daily, day, 'check_in', {'mood': mood.name});

  Future<void> checkInNote(DateTime day, String value) => _update(
    _RecordType.daily,
    day,
    'check_in_note',
    {'check_in_note': _optionalText(value)},
  );

  Future<bool> completeDaily(DateTime day) => _update(
    _RecordType.daily,
    day,
    'completed',
    const {'full_started': 1},
    complete: true,
  );

  Future<void> weeklyText(
    DateTime day, {
    required bool wentWell,
    required String value,
  }) => _update(_RecordType.weekly, weekStart(day), 'reflection', {
    wentWell ? 'went_well' : 'improve': _optionalText(value),
  });

  Future<bool> completeWeekly(DateTime day) => _update(
    _RecordType.weekly,
    weekStart(day),
    'completed',
    const {},
    complete: true,
  );

  String? _optionalText(String text) =>
      text.trim().isEmpty ? null : text.trim();

  Future<bool> _update(
    _RecordType type,
    DateTime date,
    String action,
    Map<String, Object?> values, {
    bool complete = false,
  }) async {
    final changed = await db.transaction(() async {
      final day = dayKey(date);
      final previous =
          (await db
                  .customSelect(
                    'SELECT * FROM ${type.table} WHERE ${type.date} = ?',
                    variables: [Variable(day)],
                  )
                  .getSingleOrNull())
              ?.data;
      if (complete && previous?['completed_at'] != null) return false;
      if (!complete &&
          previous != null &&
          values.entries.every((field) => previous[field.key] == field.value)) {
        return false;
      }

      final now = _clock().toUtc().toIso8601String();
      final operation = newRecordId();
      final id = previous?['id'] as String? ?? newRecordId();
      final row = {
        ...?previous,
        'id': id,
        type.date: day,
        ...values,
        if (complete) 'completed_at': now,
        'revision': operation,
      };
      final keys = row.keys.toList();
      await db.customStatement(
        'INSERT INTO ${type.table} (${keys.join(', ')}) '
        'VALUES (${List.filled(keys.length, '?').join(', ')}) '
        'ON CONFLICT(id) DO UPDATE SET '
        '${keys.where((key) => key != 'id').map((key) => '$key = excluded.$key').join(', ')}',
        row.values.toList(),
      );
      await db.customStatement(
        'INSERT INTO sync_outbox VALUES (?, ?, ?, NULL)',
        [operation, 'review.${type.name}.$action', now],
      );
      await db.customStatement('INSERT INTO review_events VALUES (?, ?, ?)', [
        operation,
        id,
        jsonEncode(row),
      ]);
      return true;
    });
    if (changed) db.notifyUpdates({TableUpdate(type.table)});
    return changed;
  }
}
