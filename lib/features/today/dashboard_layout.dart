import 'dart:convert';

import '../../core/persistence/database.dart';

enum DashboardPanel {
  tasks("Today's tasks"),
  trackers('Today’s trackers'),
  summary('Task completion'),
  activity('Activity board'),
  dailyReview('Daily review'),
  weeklyReport('Weekly review');

  const DashboardPanel(this.label);
  final String label;
}

enum PanelWidth {
  single('Single column'),
  wide('Two columns'),
  full('Full row');

  const PanelWidth(this.label);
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

  static List<DashboardTile> defaults({bool windows = false}) => [
    for (final panel in [
      DashboardPanel.activity,
      DashboardPanel.tasks,
      DashboardPanel.trackers,
    ])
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
    final row = await db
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
      if (entries.any(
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
  }) => db.customStatement(
    'INSERT OR REPLACE INTO dashboard_layout(slot, panels) VALUES (1, ?)',
    [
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
