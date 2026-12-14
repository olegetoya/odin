import 'dart:convert';

import 'package:drift/drift.dart';

import '../../app/adaptive_card_layout.dart';
export '../../app/adaptive_card_layout.dart' show PanelWidth;

import '../../core/persistence/database.dart';

enum DashboardPanel {
  tasks("Today's tasks"),
  trackers('Today’s trackers'),
  dailyReview('Daily review'),
  weeklyReport('Weekly review');

  const DashboardPanel(this.label);
  final String label;
}

typedef DashboardTile = ({DashboardPanel panel, PanelWidth width});
typedef DashboardSelection = ({
  List<DashboardTile> tiles,
  bool standard,
  bool offerUpgrade,
});

abstract final class DashboardLayout {
  static const standardVersion = 3;

  static String key(bool windows) =>
      'today.panels.${windows ? 'windows' : 'android'}';

  static List<DashboardTile> defaults({bool windows = false}) => [
    for (final panel in [DashboardPanel.tasks, DashboardPanel.trackers])
      (panel: panel, width: PanelWidth.single),
  ];

  static Future<List<DashboardTile>> load(
    OdinDatabase db, {
    bool windows = false,
  }) async => (await read(db, windows: windows)).tiles;

  static Future<DashboardSelection> read(
    OdinDatabase db, {
    bool windows = false,
  }) async {
    final standard = (
      tiles: defaults(windows: windows),
      standard: true,
      offerUpgrade: false,
    );
    final local = await db
        .customSelect(
          'SELECT value AS panels FROM analytics_preferences WHERE name = ?',
          variables: [Variable(key(windows))],
        )
        .getSingleOrNull();
    final row =
        local ??
        await db
            .customSelect('SELECT panels FROM dashboard_layout WHERE slot = 1')
            .getSingleOrNull();
    if (row == null) return standard;
    try {
      final stored = jsonDecode(row.read<String>('panels'));
      if (stored is Map &&
          stored['standardVersion'] is int &&
          (stored['standardVersion'] as int) > 0 &&
          (stored['standardVersion'] as int) <= standardVersion) {
        return standard;
      }
      final entries = stored is Map ? stored['tiles'] : stored;
      if (entries is! List) return standard;
      const oldDefaults = ['activity', 'tasks', 'trackers'];
      if (entries.length == oldDefaults.length &&
          entries.indexed.every(
            (entry) =>
                entry.$2 is Map &&
                entry.$2['panel'] == oldDefaults[entry.$1] &&
                entry.$2['width'] == PanelWidth.single.name,
          )) {
        return standard;
      }
      final seen = <DashboardPanel>{};
      final tiles = [
        for (final entry in entries)
          if (entry is Map)
            if (DashboardPanel.values
                    .where((panel) => panel.name == entry['panel'])
                    .firstOrNull
                case final DashboardPanel panel when seen.add(panel))
              (
                panel: panel,
                width:
                    PanelWidth.values
                        .where((width) => width.name == entry['width'])
                        .firstOrNull ??
                    PanelWidth.single,
              ),
      ];
      final selection = (tiles: tiles, standard: false, offerUpgrade: false);
      if (local == null &&
          entries.any(
            (entry) => entry is Map && entry['panel'] == 'weeklyReview',
          )) {
        await db.customStatement(
          'UPDATE dashboard_layout SET panels = ? WHERE slot = 1 AND panels = ?',
          [
            jsonEncode({
              'tiles': entries
                  .where(
                    (entry) =>
                        entry is! Map || entry['panel'] != 'weeklyReview',
                  )
                  .toList(),
            }),
            row.read<String>('panels'),
          ],
        );
      }
      return selection;
    } on FormatException {
      return standard;
    }
  }

  static Future<void> save(
    OdinDatabase db,
    List<DashboardTile> tiles, {
    bool standard = false,
    bool? windows,
  }) => db.customStatement(
    windows == null
        ? 'INSERT OR REPLACE INTO dashboard_layout(slot, panels) VALUES (1, ?)'
        : 'INSERT OR REPLACE INTO analytics_preferences(name, value) VALUES (?, ?)',
    [
      if (windows != null) key(windows),
      jsonEncode(
        standard
            ? {'standardVersion': standardVersion}
            : {
                'tiles': [
                  for (final tile in tiles)
                    {'panel': tile.panel.name, 'width': tile.width.name},
                ],
              },
      ),
    ],
  );
}
