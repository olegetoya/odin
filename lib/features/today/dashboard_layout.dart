import 'dart:convert';

import '../../core/persistence/database.dart';

enum DashboardPanel {
  tasks('Tasks'),
  trackers('Today’s trackers'),
  summary('Task completion'),
  activity('Activity board'),
  dailyReview('Daily review'),
  weeklyReview('Weekly planning'),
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

abstract final class DashboardLayout {
  static List<DashboardTile> defaults({bool windows = false}) => [
    for (final panel in [
      if (windows) ...[
        DashboardPanel.activity,
        DashboardPanel.summary,
      ] else ...[
        DashboardPanel.summary,
        DashboardPanel.activity,
      ],
      DashboardPanel.tasks,
      DashboardPanel.trackers,
    ])
      (panel: panel, width: PanelWidth.single),
  ];

  static Future<List<DashboardTile>> load(
    OdinDatabase db, {
    bool windows = false,
  }) async {
    final row = await db
        .customSelect('SELECT panels FROM dashboard_layout WHERE slot = 1')
        .getSingleOrNull();
    if (row == null) return defaults(windows: windows);
    try {
      final stored = jsonDecode(row.read<String>('panels'));
      if (stored is! List) return defaults(windows: windows);
      final seen = <DashboardPanel>{};
      return [
        for (final entry in stored)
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
    } on FormatException {
      return defaults(windows: windows);
    }
  }

  static Future<void> save(OdinDatabase db, List<DashboardTile> tiles) =>
      db.customStatement(
        'INSERT OR REPLACE INTO dashboard_layout(slot, panels) VALUES (1, ?)',
        [
          jsonEncode([
            for (final tile in tiles)
              {'panel': tile.panel.name, 'width': tile.width.name},
          ]),
        ],
      );
}
