import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

import '../day.dart';
import '../../features/trackers/tracker.dart';
import '../../features/insights/analytics_widget.dart';

enum Environment { development, production }

class OdinDatabase extends GeneratedDatabase {
  OdinDatabase(super.executor);

  factory OdinDatabase.open(Environment environment) => OdinDatabase(
    driftDatabase(
      name: 'odin_${environment.name}',
      native: const DriftNativeOptions(
        databaseDirectory: getApplicationSupportDirectory,
      ),
    ),
  );

  // Append one immutable SQL step per version. Fresh installs replay the same
  // steps as upgrades, in one transaction.
  static final _steps = [
    [
      'CREATE TABLE local_preferences (name TEXT PRIMARY KEY NOT NULL, value INTEGER NOT NULL)',
    ],
    [
      '''CREATE TABLE tasks (
        id TEXT PRIMARY KEY NOT NULL,
        day TEXT NOT NULL,
        title TEXT NOT NULL,
        position INTEGER NOT NULL,
        done INTEGER NOT NULL CHECK (done IN (0, 1)),
        start_minute INTEGER CHECK (start_minute BETWEEN 0 AND 1439),
        reminder_minutes INTEGER CHECK (
          reminder_minutes IS NULL OR (reminder_minutes >= 0 AND start_minute IS NOT NULL)
        ),
        source_id TEXT,
        moved_to TEXT,
        deleted INTEGER NOT NULL CHECK (deleted IN (0, 1)),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        revision TEXT NOT NULL
      )''',
      'CREATE INDEX tasks_day_position ON tasks(day, position)',
      '''CREATE TABLE task_events (
        operation_id TEXT NOT NULL,
        task_id TEXT NOT NULL,
        day TEXT NOT NULL,
        before_json TEXT,
        after_json TEXT NOT NULL,
        PRIMARY KEY (operation_id, task_id)
      )''',
      'CREATE INDEX task_events_day ON task_events(day)',
      '''CREATE TABLE sync_outbox (
        id TEXT PRIMARY KEY NOT NULL,
        kind TEXT NOT NULL,
        occurred_at TEXT NOT NULL,
        undoes TEXT
      )''',
    ],
    [
      '''CREATE TABLE trackers (
        id TEXT PRIMARY KEY NOT NULL, title TEXT NOT NULL, kind TEXT NOT NULL,
        icon TEXT NOT NULL, unit TEXT NOT NULL, start_day TEXT NOT NULL,
        archived_day TEXT, position INTEGER NOT NULL,
        revision TEXT NOT NULL, deleted INTEGER NOT NULL
      )''',
      '''CREATE TABLE tracker_goal_versions (
        id TEXT PRIMARY KEY NOT NULL, tracker_id TEXT NOT NULL, effective_day TEXT NOT NULL,
        target INTEGER NOT NULL CHECK (target BETWEEN 1 AND 7),
        completion_xp INTEGER NOT NULL CHECK (completion_xp >= 0),
        weekly_xp INTEGER NOT NULL CHECK (weekly_xp >= 0),
        limit_value REAL CHECK (limit_value >= 0),
        revision TEXT NOT NULL, deleted INTEGER NOT NULL,
        UNIQUE (tracker_id, effective_day)
      )''',
      '''CREATE TABLE tracker_entries (
        id TEXT PRIMARY KEY NOT NULL, tracker_id TEXT NOT NULL, day TEXT NOT NULL,
        value_json TEXT, note TEXT,
        revision TEXT NOT NULL, deleted INTEGER NOT NULL,
        UNIQUE (tracker_id, day)
      )''',
      '''CREATE TABLE rest_days (
        id TEXT PRIMARY KEY NOT NULL, day TEXT NOT NULL UNIQUE, scope TEXT NOT NULL,
        revision TEXT NOT NULL, deleted INTEGER NOT NULL
      )''',
      '''CREATE TABLE sickness_periods (
        id TEXT PRIMARY KEY NOT NULL, start_day TEXT NOT NULL, end_day TEXT,
        revision TEXT NOT NULL, deleted INTEGER NOT NULL
      )''',
      '''CREATE UNIQUE INDEX one_open_sickness_period
         ON sickness_periods((1)) WHERE end_day IS NULL AND deleted = 0''',
      '''CREATE TABLE tracker_events (
        operation_id TEXT NOT NULL, entity TEXT NOT NULL, record_id TEXT NOT NULL,
        before_json TEXT, after_json TEXT NOT NULL,
        PRIMARY KEY (operation_id, entity, record_id)
      )''',
      '''CREATE TABLE tracker_defaults (
        slot INTEGER PRIMARY KEY CHECK (slot = 1), data_json TEXT NOT NULL
      )''',
    ],
    [
      '''CREATE TABLE daily_reviews (
        id TEXT PRIMARY KEY NOT NULL, day TEXT NOT NULL UNIQUE,
        reflection TEXT, mood TEXT, check_in_note TEXT, completed_at TEXT,
        full_started INTEGER NOT NULL DEFAULT 0,
        revision TEXT NOT NULL
      )''',
      '''CREATE TABLE weekly_reviews (
        id TEXT PRIMARY KEY NOT NULL, monday TEXT NOT NULL UNIQUE,
        went_well TEXT, improve TEXT, completed_at TEXT, revision TEXT NOT NULL
      )''',
      '''CREATE TABLE review_events (
        operation_id TEXT PRIMARY KEY NOT NULL, record_id TEXT NOT NULL,
        payload TEXT NOT NULL
      )''',
    ],
    [
      // Keep value changes from mixed operations, including their Undo snapshots.
      r'''DELETE FROM tracker_events WHERE entity = 'entry' AND
         (CASE WHEN json_extract(before_json, '$.deleted') = 0
           THEN json_extract(before_json, '$.value_json') END)
         IS
         (CASE WHEN json_extract(after_json, '$.deleted') = 0
           THEN json_extract(after_json, '$.value_json') END) AND
         (json_extract(before_json, '$.note') IS NOT NULL OR
          json_extract(after_json, '$.note') IS NOT NULL)''',
      '''UPDATE sync_outbox SET undoes = NULL
         WHERE undoes IN (
           SELECT id FROM sync_outbox WHERE kind IN ('tracker.entry', 'tracker.undo')
           AND NOT EXISTS (SELECT 1 FROM tracker_events WHERE operation_id = id)
         )''',
      '''DELETE FROM sync_outbox WHERE kind IN ('tracker.entry', 'tracker.undo')
         AND NOT EXISTS (SELECT 1 FROM tracker_events WHERE operation_id = id)''',
      r'''UPDATE tracker_events SET
         before_json = CASE WHEN json_extract(before_json, '$.value_json') IS NULL
           AND json_extract(before_json, '$.note') IS NOT NULL
           THEN json_set(json_remove(before_json, '$.note'), '$.deleted', 1)
           ELSE json_remove(before_json, '$.note') END,
         after_json = CASE WHEN json_extract(after_json, '$.value_json') IS NULL
           AND json_extract(after_json, '$.note') IS NOT NULL
           THEN json_set(json_remove(after_json, '$.note'), '$.deleted', 1)
           ELSE json_remove(after_json, '$.note') END
         WHERE entity = 'entry' ''',
      'UPDATE tracker_entries SET deleted = 1 WHERE value_json IS NULL',
      'ALTER TABLE tracker_entries DROP COLUMN note',
    ],
    [
      '''CREATE TABLE dashboard_layout (
        slot INTEGER PRIMARY KEY CHECK (slot = 1),
        panels TEXT NOT NULL
      )''',
    ],
    [
      'ALTER TABLE sickness_periods ADD COLUMN reason TEXT',
      '''CREATE TABLE review_modes (
        id INTEGER PRIMARY KEY,
        kind TEXT NOT NULL CHECK (kind IN ('daily', 'weekly')),
        day TEXT NOT NULL,
        enabled INTEGER NOT NULL CHECK (enabled IN (0, 1))
      )''',
      'CREATE INDEX review_modes_kind_day ON review_modes(kind, day, id)',
      // Existing workspaces keep the policy under which past days were judged.
      '''INSERT INTO review_modes(kind, day, enabled)
         SELECT kind, '0001-01-01', 1
         FROM (SELECT 'daily' AS kind UNION ALL SELECT 'weekly')
         WHERE EXISTS (SELECT 1 FROM local_preferences WHERE name = 'review_first_use')
            OR EXISTS (SELECT 1 FROM daily_reviews)
            OR EXISTS (SELECT 1 FROM weekly_reviews)''',
      '''INSERT INTO review_modes(kind, day, enabled)
         SELECT kind, date('now', 'localtime'), 0 FROM review_modes''',
      r'''UPDATE dashboard_layout
         SET panels = json_insert(panels, '$[#]',
           json_object('panel', 'weeklyReport', 'width', 'single'))
         WHERE json_valid(panels) AND EXISTS (
           SELECT 1 FROM json_each(panels) WHERE
             CASE WHEN type = 'object' THEN json_extract(value, '$.panel') END = 'weeklyReview'
         )''',
    ],
    [
      '''CREATE TABLE analytics_preferences (
        name TEXT PRIMARY KEY NOT NULL,
        value TEXT NOT NULL
      )''',
    ],
    [
      'ALTER TABLE tasks ADD COLUMN end_minute INTEGER CHECK (end_minute BETWEEN 0 AND 1439)',
      'ALTER TABLE tasks ADD COLUMN ends_next_day INTEGER NOT NULL DEFAULT 0 CHECK (ends_next_day IN (0, 1))',
      'CREATE TABLE legacy_habit_protection (day TEXT PRIMARY KEY NOT NULL)',
      """INSERT INTO legacy_habit_protection(day)
         SELECT day FROM rest_days WHERE deleted = 0 AND scope = 'tasksAndHabits'
           AND day <= date('now', 'localtime')""",
      'ALTER TABLE sickness_periods ADD COLUMN legacy_before TEXT',
      """UPDATE sickness_periods SET legacy_before = date('now', 'localtime')""",
    ],
    [
      'ALTER TABLE tasks ADD COLUMN series_id TEXT',
      'CREATE INDEX task_series_occurrence ON tasks(series_id, day)',
      """CREATE TABLE task_series_versions (
        id TEXT PRIMARY KEY NOT NULL, series_id TEXT NOT NULL, effective_day TEXT NOT NULL,
        until_day TEXT, rule_json TEXT NOT NULL, task_json TEXT NOT NULL,
        revision TEXT NOT NULL, deleted INTEGER NOT NULL DEFAULT 0
      )""",
      'CREATE INDEX task_series_effective ON task_series_versions(series_id, effective_day)',
      """CREATE TABLE task_series_events (
        operation_id TEXT NOT NULL, version_id TEXT NOT NULL,
        before_json TEXT, after_json TEXT NOT NULL, PRIMARY KEY (operation_id, version_id)
      )""",
    ],
    [
      """UPDATE trackers SET archived_day = MAX(start_day, date('now', 'localtime'),
            COALESCE((SELECT MAX(day) FROM tracker_entries
              WHERE tracker_id = trackers.id AND deleted = 0), start_day))
         WHERE kind = 'boolean' AND archived_day IS NULL AND deleted = 0""",
      for (final event in ['INSERT', 'UPDATE OF archived_day, kind, deleted'])
        """CREATE TRIGGER archive_legacy_boolean_${event == 'INSERT' ? 'insert' : 'update'}
          AFTER $event ON trackers
          WHEN NEW.kind = 'boolean' AND NEW.archived_day IS NULL AND NEW.deleted = 0
          BEGIN
            UPDATE trackers SET archived_day = MAX(NEW.start_day, date('now', 'localtime'),
              COALESCE((SELECT MAX(day) FROM tracker_entries
                WHERE tracker_id = NEW.id AND deleted = 0), NEW.start_day))
            WHERE id = NEW.id;
          END""",
    ],
    [
      'DROP TRIGGER archive_legacy_boolean_insert',
      'DROP TRIGGER archive_legacy_boolean_update',
      r"""CREATE TEMP TABLE retired_tracker_events AS
         SELECT operation_id, entity, record_id FROM tracker_events WHERE
         (entity = 'tracker' AND record_id IN (SELECT id FROM trackers WHERE kind = 'boolean'))
         OR (entity IN ('entry', 'goal') AND
           json_extract(after_json, '$.tracker_id') IN (SELECT id FROM trackers WHERE kind = 'boolean'))""",
      """DELETE FROM tracker_events WHERE (operation_id, entity, record_id) IN
         (SELECT operation_id, entity, record_id FROM retired_tracker_events)""",
      """DELETE FROM retired_tracker_events
         WHERE operation_id IN (SELECT operation_id FROM tracker_events)""",
      """UPDATE sync_outbox SET undoes = NULL
         WHERE undoes IN (SELECT operation_id FROM retired_tracker_events)""",
      """DELETE FROM sync_outbox
         WHERE id IN (SELECT operation_id FROM retired_tracker_events)""",
      'DROP TABLE retired_tracker_events',
      ...[
        for (final table in ['tracker_entries', 'tracker_goal_versions'])
          "DELETE FROM $table WHERE tracker_id IN (SELECT id FROM trackers WHERE kind = 'boolean')",
      ],
      r"""DELETE FROM tracker_defaults WHERE json_extract(data_json, '$.kind') = 'boolean'""",
      "DELETE FROM trackers WHERE kind = 'boolean'",
    ],
    [
      r"""CREATE TEMP TABLE retired_tracker_events AS
         SELECT operation_id, entity, record_id FROM tracker_events WHERE
         (entity = 'tracker' AND record_id IN (SELECT id FROM trackers WHERE kind = 'text'))
         OR (entity IN ('entry', 'goal') AND
           json_extract(after_json, '$.tracker_id') IN (SELECT id FROM trackers WHERE kind = 'text'))""",
      """DELETE FROM tracker_events WHERE (operation_id, entity, record_id) IN
         (SELECT operation_id, entity, record_id FROM retired_tracker_events)""",
      """DELETE FROM retired_tracker_events
         WHERE operation_id IN (SELECT operation_id FROM tracker_events)""",
      """UPDATE sync_outbox SET undoes = NULL
         WHERE undoes IN (SELECT operation_id FROM retired_tracker_events)""",
      """DELETE FROM sync_outbox
         WHERE id IN (SELECT operation_id FROM retired_tracker_events)""",
      'DROP TABLE retired_tracker_events',
      ...[
        for (final table in ['tracker_entries', 'tracker_goal_versions'])
          "DELETE FROM $table WHERE tracker_id IN (SELECT id FROM trackers WHERE kind = 'text')",
      ],
      r"""DELETE FROM tracker_defaults WHERE json_extract(data_json, '$.kind') = 'text'""",
      "DELETE FROM trackers WHERE kind = 'text'",
    ],
    ['CREATE TABLE goals (id TEXT PRIMARY KEY NOT NULL, data TEXT NOT NULL)'],
    [
      r"""UPDATE analytics_preferences
         SET value = (SELECT json_group_array(json(item.value))
           FROM json_each(analytics_preferences.value) AS item
           WHERE item.type = 'object'
             AND json_extract(item.value, '$.id') NOT IN (SELECT id FROM goals))
         WHERE name IN ('widget.placements.windows', 'widget.placements.android')
           AND json_valid(value) AND json_type(value) = 'array'""",
      """UPDATE analytics_preferences
         SET value = (SELECT json_group_array(item.value)
           FROM json_each(analytics_preferences.value) AS item
           WHERE item.type = 'text'
             AND item.value NOT IN (SELECT 'widget:' || id FROM goals))
         WHERE name IN ('overview.order.windows', 'overview.order.android')
           AND json_valid(value) AND json_type(value) = 'array'""",
      r"""UPDATE analytics_preferences
         SET value = (SELECT json_group_array(json_remove(item.value, '$.hidden'))
           FROM json_each(analytics_preferences.value) AS item WHERE item.type = 'object')
         WHERE name = 'pins' AND json_valid(value) AND json_type(value) = 'array'""",
    ],
    ["ALTER TABLE trackers ADD COLUMN archive_gaps TEXT NOT NULL DEFAULT '[]'"],
    [
      '''ALTER TABLE tracker_entries ADD COLUMN duration_carry_ms INTEGER
         NOT NULL DEFAULT 0 CHECK (duration_carry_ms BETWEEN 0 AND 59999)''',
      '''CREATE TABLE duration_sessions (
         tracker_id TEXT PRIMARY KEY NOT NULL REFERENCES trackers(id),
         id TEXT UNIQUE NOT NULL, started_utc_ms INTEGER NOT NULL,
         clock_id TEXT NOT NULL, started_tick_ms INTEGER NOT NULL
      )''',
    ],
  ];

  @override
  int get schemaVersion => _steps.length;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  Future<void> _migrate(int from, int to) async {
    if (from > to || to > schemaVersion) {
      throw UnsupportedError('Unsupported schema transition $from to $to');
    }
    await transaction(() async {
      for (var index = from; index < to; index++) {
        if (index == 11) await _migrateTrackerWidgets();
        if (index == 12) await _migrateTrackerWidgets(statistics: true);
        for (final statement in _steps[index]) {
          await customStatement(statement);
        }
        if (index == 13) await _migrateGoals();
      }
    });
  }

  Future<void> _migrateTrackerWidgets({bool statistics = false}) async {
    final trackers = {
      for (final row in await customSelect(
        'SELECT id FROM trackers WHERE kind = ?',
        variables: [Variable(statistics ? 'text' : 'boolean')],
      ).get())
        row.read<String>('id'),
    };
    final sources = <String, WidgetSource>{
      for (final source in GeneralSource.values)
        source.id: WidgetSource.general(source),
    };
    if (statistics) {
      for (final row in await customSelect(
        'SELECT * FROM trackers WHERE deleted = 0',
      ).get()) {
        final kind = TrackerKind.values
            .where((kind) => kind.name == row.read<String>('kind'))
            .firstOrNull;
        if (kind == null) continue;
        final unit = TrackerUnit.values
            .where((unit) => unit.name == row.read<String>('unit'))
            .firstOrNull;
        final source = WidgetSource.tracker(
          Tracker(
            id: row.read<String>('id'),
            title: row.read<String>('title'),
            kind: kind,
            icon: TrackerIcon.chartLine,
            unit: unit ?? kind.units.first,
            start: DateTime.parse(row.read<String>('start_day')),
            revision: row.read<String>('revision'),
          ),
        );
        sources[source.id] = source;
      }
    }
    bool comparisonSupported(Map row) {
      final source = sources[row['source']];
      return source != null &&
          source.views.contains(WidgetView.comparison) &&
          source
              .measures(WidgetView.comparison)
              .any((measure) => measure.name == row['measure']);
    }

    final invalid = {for (final id in trackers) 'tracker:$id'};
    final preferences = <String, List<dynamic>>{};
    final original = <String, String>{};
    for (final row in await customSelect(
      "SELECT name, value FROM analytics_preferences WHERE json_valid(value) AND json_type(value) = 'array'",
    ).get()) {
      final name = row.read<String>('name');
      final value = row.read<String>('value');
      preferences[name] = jsonDecode(value) as List<dynamic>;
      original[name] = jsonEncode(preferences[name]);
    }
    bool retiredSource(Object? id) =>
        invalid.contains(id) ||
        statistics && id is String && id.startsWith('computed:');
    final computed = preferences['computed.sources'] ?? [];
    if (statistics) computed.clear();

    while (true) {
      final removed = computed
          .whereType<Map>()
          .where(
            (entry) =>
                invalid.contains(entry['left']) ||
                invalid.contains(entry['right']),
          )
          .toList();
      if (removed.isEmpty) break;
      for (final entry in removed) {
        invalid.add('computed:${entry['id']}');
        computed.remove(entry);
      }
    }
    final definitions = preferences['widget.definitions'] ?? [];
    final removedDefinitions = <Object?>{};
    definitions.removeWhere((entry) {
      if (entry is! Map) return false;
      if (statistics) {
        if (['history', 'journal'].contains(entry['view'])) {
          removedDefinitions.add(entry['id']);
          return true;
        }
        if (entry['view'] == 'heatmap') entry['view'] = 'board';
        if (entry['view'] == 'cumulative') {
          entry['view'] = 'line';
          entry['runningTotal'] = true;
        }
        entry.remove('historyRows');
      }
      if (trackers.contains(entry['compareTracker'])) {
        entry.remove('compareTracker');
      }
      final rows = entry['comparisonMetrics'];
      final comparison = entry['view'] == 'comparison';
      if (rows is List) {
        rows.removeWhere(
          (row) =>
              row is Map &&
              (retiredSource(row['source']) ||
                  statistics && comparison && !comparisonSupported(row)),
        );
      }
      final valid =
          !retiredSource(entry['source']) &&
          (!statistics || !comparison || comparisonSupported(entry));
      if (valid) {
        final source = sources[entry['source']];
        if (statistics &&
            !comparison &&
            source != null &&
            entry['view'] != 'goal') {
          final view = WidgetView.values
              .where((value) => value.name == entry['view'])
              .firstOrNull;
          if (view == null) return false;
          if (!source.views.contains(view)) {
            removedDefinitions.add(entry['id']);
            return true;
          }
          final measures = source.measures(view);
          if (!measures.any((measure) => measure.name == entry['measure']) &&
              !(view == WidgetView.metric && entry['measure'] == 'count')) {
            entry['measure'] = measures.first.name;
          }
        }
        return false;
      }
      if (comparison && rows is List && rows.isNotEmpty) {
        final next = rows.removeAt(0) as Map;
        entry['source'] = next['source'];
        entry['measure'] = next['measure'];
        entry.remove('galleryPreset');
        return false;
      }
      removedDefinitions.add(entry['id']);
      return true;
    });
    final pins = preferences['pins'] ?? [];
    pins.removeWhere((pin) {
      if (pin is! Map ||
          !(trackers.contains(pin['tracker']) ||
              trackers.contains(pin['trackerId']) ||
              removedDefinitions.contains(pin['definition']))) {
        return false;
      }
      return true;
    });
    for (final entry in preferences.entries) {
      final name = entry.key;
      final rows = entry.value;
      if (name.startsWith('widget.placements.')) {
        rows.removeWhere(
          (item) => item is Map && removedDefinitions.contains(item['id']),
        );
      }
      if (name.startsWith('overview.order.')) {
        rows.removeWhere(
          (item) => removedDefinitions.any((id) => item == 'widget:$id'),
        );
      }
      final updated = jsonEncode(rows);
      if (updated != original[name]) {
        await customStatement(
          'UPDATE analytics_preferences SET value = ? WHERE name = ?',
          [updated, name],
        );
      }
    }
  }

  Future<void> _migrateGoals() async {
    final row = await customSelect(
      "SELECT value FROM analytics_preferences WHERE name = 'widget.definitions' AND json_valid(value) AND json_type(value) = 'array'",
    ).getSingleOrNull();
    if (row == null) return;
    final definitions = jsonDecode(row.read<String>('value')) as List;
    final knownSources = {
      for (final source in GeneralSource.values) source.id,
      for (final row in await customSelect(
        'SELECT id FROM trackers WHERE deleted = 0',
      ).get())
        'tracker:${row.read<String>('id')}',
    };
    final remaining = [];
    for (final entry in definitions) {
      if (entry is! Map || entry['view'] != 'goal') {
        remaining.add(entry);
        continue;
      }
      final id = entry['id'];
      final target = entry['goal'];
      if (id is! String || target is! num || !target.isFinite) {
        remaining.add(entry);
        continue;
      }
      final now = localDay(DateTime.now());
      DateTime? day(Object? value) =>
          DateTime.tryParse(value?.toString() ?? '');
      final from = day(entry['start']);
      final to = day(entry['end']);
      final explicit = from != null && to != null && !to.isBefore(from);
      await customStatement(
        'INSERT OR IGNORE INTO goals(id, data) VALUES (?, ?)',
        [
          id,
          jsonEncode({
            'id': id,
            'source': entry['source'],
            'measure': entry['measure'],
            'target': target,
            if (!knownSources.contains(entry['source']))
              'legacyReason':
                  'This saved goal refers to an unavailable source.',
            if (entry['measure'] == 'latest') 'legacyReason': 'Last recorded value is retained as a read-only legacy result.',

            'start': dayKey(explicit ? from : now),
            'end': dayKey(explicit ? to : now),
            if (!explicit) 'legacyPeriod': entry['period'] ?? 'last30',
            'title': entry['title'],
            'upper': entry['upperLimit'],
            'ring': entry['ring'],
          }),
        ],
      );
    }
    await customStatement(
      "UPDATE analytics_preferences SET value = ? WHERE name = 'widget.definitions'",
      [jsonEncode(remaining)],
    );
  }

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) => _migrate(0, schemaVersion),
    onUpgrade: (_, from, to) => _migrate(from, to),
  );

  Future<Map<String, int>> preferences() async => {
    for (final row in await customSelect(
      'SELECT name, value FROM local_preferences',
    ).get())
      row.read<String>('name'): row.read<int>('value'),
  };

  Future<void> save(String name, int value) => customStatement(
    'INSERT OR REPLACE INTO local_preferences(name, value) VALUES (?, ?)',
    [name, value],
  );
}
