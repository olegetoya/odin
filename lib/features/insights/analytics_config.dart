import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/persistence/database.dart';
import '../../core/record_id.dart';
import '../today/dashboard_layout.dart';
import 'charts.dart';
import 'statistics.dart';

enum PinMetric {
  tasks('Task completion'),
  habits('Habit adherence'),
  perfect('Perfect days'),
  reports('Report consistency');

  const PinMetric(this.label);
  final String label;
}

enum AnalyticsPanel {
  metrics('Key metrics'),
  board('Activity board'),
  trend('Task trend'),
  goals('Habit progress'),
  observations('Observations');

  const AnalyticsPanel(this.label);
  final String label;
}

typedef AnalyticsTile = ({AnalyticsPanel panel, PanelWidth width});

class ChartPin {
  ChartPin({
    String? id,
    required this.period,
    required this.chart,
    this.trackerId,
    this.range,
    this.width = PanelWidth.single,
    this.hidden = false,
    this.asMetric = false,
    this.metric = PinMetric.tasks,
    this.unavailableChart,
  }) : id = id ?? newRecordId();
  final String id;
  final StatsPeriod period;
  final ChartKind chart;
  final String? trackerId;
  final DateSpan? range;
  final PanelWidth width;
  final bool hidden, asMetric;
  final PinMetric metric;
  final String? unavailableChart;

  ChartPin copyWith({PanelWidth? width, bool? hidden}) => ChartPin(
    id: id,
    period: period,
    chart: chart,
    trackerId: trackerId,
    range: range,
    width: width ?? this.width,
    hidden: hidden ?? this.hidden,
    asMetric: asMetric,
    metric: metric,
    unavailableChart: unavailableChart,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'period': period.name,
    'chart': unavailableChart ?? chart.name,
    'tracker': trackerId,
    'start': range?.start.toIso8601String(),
    'end': range?.end.toIso8601String(),
    'width': width.name,
    'hidden': hidden,
    'metric': asMetric,
    'metric_kind': metric.name,
  };

  static ChartPin? parse(Object? value) {
    if (value is! Map || value['id'] is! String) return null;
    final start = DateTime.tryParse(value['start'] as String? ?? '');
    final end = DateTime.tryParse(value['end'] as String? ?? '');
    final display = value['chart'];
    final chart = ChartKind.values
        .where((item) => item.name == display)
        .firstOrNull;
    return ChartPin(
      id: value['id'] as String,
      trackerId: value['tracker'] as String?,
      period:
          StatsPeriod.values
              .where((item) => item.name == value['period'])
              .firstOrNull ??
          StatsPeriod.week,
      chart: chart ?? ChartKind.line,
      unavailableChart: chart == null && display is String ? display : null,
      range: start == null || end == null ? null : (start: start, end: end),
      width:
          PanelWidth.values
              .where((item) => item.name == value['width'])
              .firstOrNull ??
          PanelWidth.single,
      hidden: value['hidden'] == true,
      asMetric: value['metric'] == true,
      metric:
          PinMetric.values
              .where((kind) => kind.name == value['metric_kind'])
              .firstOrNull ??
          PinMetric.tasks,
    );
  }
}

class AnalyticsConfig {
  const AnalyticsConfig(this.db);
  final OdinDatabase db;

  static List<AnalyticsTile> defaults() => [
    for (final panel in AnalyticsPanel.values)
      (
        panel: panel,
        width: panel == AnalyticsPanel.metrics
            ? PanelWidth.full
            : PanelWidth.single,
      ),
  ];

  Future<List<Object?>?> _read(String key) async {
    final row = await db
        .customSelect(
          'SELECT value FROM analytics_preferences WHERE name = ?',
          variables: [Variable(key)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    try {
      final result = jsonDecode(row.read<String>('value'));
      return result is List ? result : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _save(String key, List<Object> values) => db.customStatement(
    'INSERT OR REPLACE INTO analytics_preferences(name, value) VALUES (?, ?)',
    [key, jsonEncode(values)],
  );

  Future<List<AnalyticsTile>> layout() async {
    final raw = await _read('layout');
    if (raw == null) return defaults();
    final seen = <AnalyticsPanel>{};
    return [
      for (final item in raw.whereType<Map>())
        if (AnalyticsPanel.values
                .where((p) => p.name == item['panel'])
                .firstOrNull
            case final AnalyticsPanel panel when seen.add(panel))
          (
            panel: panel,
            width:
                PanelWidth.values
                    .where((w) => w.name == item['width'])
                    .firstOrNull ??
                PanelWidth.single,
          ),
    ];
  }

  Future<void> saveLayout(List<AnalyticsTile> layout) => _save('layout', [
    for (final tile in layout)
      {'panel': tile.panel.name, 'width': tile.width.name},
  ]);

  Future<List<ChartPin>> pins() async => [
    for (final item in await _read('pins') ?? [])
      if (ChartPin.parse(item) case final ChartPin pin) pin,
  ];

  Future<void> savePins(List<ChartPin> pins) =>
      _save('pins', pins.map((pin) => pin.toJson()).toList());
  Future<void> addPin(ChartPin pin) => db.transaction(() async {
    await savePins([...(await pins()), pin]);
  });
}
