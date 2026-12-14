import 'package:drift/drift.dart';

import '../core/persistence/database.dart';

/// Uses the same metadata transaction as the layout write. Source rows serve
/// as guards when Undo would bring back placements that reference them.
class LayoutResetUndo {
  LayoutResetUndo(this.db, this.keys, {this.guardSources = false});

  final OdinDatabase db;
  final List<String> keys;
  final bool guardSources;
  late final List<String?> _before;
  late final List<String?> _after;
  late final List<String> _sources;

  Future<List<String?>> _read() async => [
    for (final key in keys)
      (await db
              .customSelect(
                'SELECT value FROM analytics_preferences WHERE name = ?',
                variables: [Variable(key)],
              )
              .getSingleOrNull())
          ?.read<String>('value'),
  ];

  Future<List<String>> _sourceRows() async => [
    for (final row
        in await db
            .customSelect(
              "SELECT value FROM analytics_preferences WHERE name = 'widget.definitions' "
              'UNION ALL SELECT data AS value FROM goals ORDER BY value',
            )
            .get())
      row.read<String>('value'),
    for (final row
        in await db
            .customSelect(
              'SELECT id FROM trackers WHERE deleted = 0 ORDER BY id',
            )
            .get())
      row.read<String>('id'),
  ];

  Future<void> start() async => _before = await _read();

  Future<void> finish() async {
    _after = await _read();
    _sources = guardSources ? await _sourceRows() : [];
  }

  Future<bool> restore() => db.transaction(() async {
    final current = await _read();
    if (current.indexed.any((value) => value.$2 != _after[value.$1])) {
      return false;
    }
    if (guardSources) {
      final currentSources = await _sourceRows();
      if (currentSources.length != _sources.length ||
          currentSources.indexed.any((row) => row.$2 != _sources[row.$1])) {
        return false;
      }
    }
    for (final (index, key) in keys.indexed) {
      if (_before[index] case final value?) {
        await db.customStatement(
          'INSERT OR REPLACE INTO analytics_preferences(name, value) VALUES (?, ?)',
          [key, value],
        );
      } else {
        await db.customStatement(
          'DELETE FROM analytics_preferences WHERE name = ?',
          [key],
        );
      }
    }
    return true;
  });
}
