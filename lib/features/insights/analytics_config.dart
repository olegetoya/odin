import 'dart:convert';

import '../goals/goal_repository.dart';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../../core/persistence/database.dart';
import '../../core/record_id.dart';
import '../../app/adaptive_card_layout.dart';
import 'analytics_widget.dart';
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
  observations('Observations'),
  completion('Task completion'),
  completed('Completed tasks'),
  adherence('Habit adherence'),
  perfect('Perfect days'),
  completedTrend('Completed tasks chart'),
  performance('Habit performance'),
  coverage('Data coverage'),
  reports('Report consistency');

  bool get compact => switch (this) {
    completion ||
    completed ||
    adherence ||
    perfect ||
    coverage ||
    reports => true,
    _ => false,
  };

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
    this.asMetric = false,
    this.metric = PinMetric.tasks,
    this.unavailableChart,
    this.definitionId,
    this.platform,
  }) : id = id ?? newRecordId();
  final String id;
  final StatsPeriod period;
  final ChartKind chart;
  final String? trackerId;
  final DateSpan? range;
  final PanelWidth width;
  final bool asMetric;
  final PinMetric metric;
  final String? unavailableChart, definitionId, platform;

  ChartPin copyWith({
    String? id,
    PanelWidth? width,
    StatsPeriod? period,
    DateSpan? range,
    String? definitionId,
    String? platform,
  }) => ChartPin(
    id: id ?? this.id,
    period: period ?? this.period,
    chart: chart,
    trackerId: trackerId,
    range: period != null && period != StatsPeriod.custom
        ? null
        : range ?? this.range,
    width: width ?? this.width,
    asMetric: asMetric,
    metric: metric,
    unavailableChart: unavailableChart,
    definitionId: definitionId ?? this.definitionId,
    platform: platform ?? this.platform,
  );

  bool onPlatform(bool windows) =>
      platform == null || platform == AnalyticsConfig.platformName(windows);

  factory ChartPin.forWidget(
    AnalyticsWidgetDefinition definition,
    bool windows,
  ) => ChartPin(
    definitionId: definition.id,
    platform: AnalyticsConfig.platformName(windows),
    chart: ChartKind.line,
    period: definition.period == StatsPeriod.custom
        ? StatsPeriod.last30
        : definition.period ?? StatsPeriod.last30,
    width: switch (definition.view) {
      WidgetView.goal => PanelWidth.wide,
      WidgetView.metric => PanelWidth.single,
      _ => PanelWidth.full,
    },
  );

  StatsPeriod effectivePeriod(AnalyticsWidgetDefinition definition) =>
      definition.view == WidgetView.goal ? definition.period ?? period : period;

  DateSpan resolve(AnalyticsWidgetDefinition definition, Statistics stats) {
    final pinned = period.span(stats.today, stats.first, stats.today, range);
    return definition.view == WidgetView.goal
        ? definition.resolve(stats, pinned)
        : pinned;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'period': period.name,
    'chart': unavailableChart ?? chart.name,
    'tracker': trackerId,
    'start': range?.start.toIso8601String(),
    'end': range?.end.toIso8601String(),
    'width': width.name,
    'metric': asMetric,
    'metric_kind': metric.name,
    if (definitionId != null) 'definition': definitionId,
    if (platform != null) 'platform': platform,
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
      definitionId: value['definition'] as String?,
      platform: value['platform'] as String?,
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
      asMetric: value['metric'] == true,
      metric:
          PinMetric.values
              .where((kind) => kind.name == value['metric_kind'])
              .firstOrNull ??
          PinMetric.tasks,
    );
  }
}

class WidgetPlacement {
  const WidgetPlacement({
    required this.id,
    required this.width,
    this.hidden = false,
    this.followPage = false,
    this.period,
    this.range,
  });

  final String id;
  final PanelWidth width;
  final bool hidden, followPage;
  final StatsPeriod? period;
  final DateSpan? range;

  factory WidgetPlacement.forDefinition(AnalyticsWidgetDefinition definition) =>
      WidgetPlacement(
        id: definition.id,
        width: definition.view == WidgetView.metric
            ? PanelWidth.single
            : PanelWidth.full,
      );

  WidgetPlacement copyWith({PanelWidth? width, bool? hidden}) =>
      WidgetPlacement(
        id: id,
        width: width ?? this.width,
        hidden: hidden ?? this.hidden,
        followPage: followPage,
        period: period,
        range: range,
      );

  WidgetPlacement withPeriod(
    StatsPeriod? period,
    DateSpan? range, {
    bool followPage = false,
  }) => WidgetPlacement(
    id: id,
    width: width,
    hidden: hidden,
    followPage: followPage,
    period: period,
    range: range,
  );

  DateSpan resolve(
    AnalyticsWidgetDefinition definition,
    Statistics stats,
    DateSpan follow,
  ) => followPage && definition.view != WidgetView.goal
      ? follow
      : (definition.view == WidgetView.goal
                ? null
                : period?.span(stats.today, stats.first, stats.today, range)) ??
            definition.resolve(stats, follow);

  StatsPeriod effectivePeriod(
    AnalyticsWidgetDefinition definition,
    StatsPeriod page,
  ) => followPage && definition.view != WidgetView.goal
      ? page
      : (definition.view == WidgetView.goal ? null : period) ??
            definition.period ??
            page;

  Map<String, Object?> toJson() => {
    'id': id,
    'width': width.name,
    'hidden': hidden,
    if (followPage) 'followPage': true,
    'period': period?.name,
    'start': range?.start.toIso8601String(),
    'end': range?.end.toIso8601String(),
  };

  static WidgetPlacement? parse(Object? raw) {
    if (raw is! Map || raw['id'] is! String) return null;
    final start = raw['start'], end = raw['end'];
    final from = start is String ? DateTime.tryParse(start) : null;
    final to = end is String ? DateTime.tryParse(end) : null;
    final range = from == null || to == null || to.isBefore(from)
        ? null
        : (start: from, end: to);
    final period = StatsPeriod.values
        .where((item) => item.name == raw['period'])
        .firstOrNull;
    return WidgetPlacement(
      id: raw['id'] as String,
      width:
          PanelWidth.values
              .where((item) => item.name == raw['width'])
              .firstOrNull ??
          PanelWidth.full,
      hidden: raw['hidden'] == true,
      followPage: raw['followPage'] == true,
      period: period == StatsPeriod.custom && range == null ? null : period,
      range: range,
    );
  }
}

class WidgetRemoval {
  const WidgetRemoval(
    this.before,
    this.removed,
    this.definitions,
    this.order,
    this.windows,
    this.removedPins,
  );
  final Map<bool, List<WidgetPlacement>> before;
  final Map<bool, Set<String>> removed;
  final List<AnalyticsWidgetDefinition> definitions;
  final List<String> order;
  final bool windows;
  final List<ChartPin> removedPins;
}

class AnalyticsConfig {
  const AnalyticsConfig(this.db);
  final OdinDatabase db;
  static final _pinChanges = Expando<ValueNotifier<int>>();
  ValueNotifier<int> get pinChanges => _pinChanges[db] ??= ValueNotifier(0);
  void notifyPinsChanged() => pinChanges.value++;

  static List<AnalyticsTile> defaults() => [
    for (final panel in AnalyticsPanel.values.take(5))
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

  static PanelWidth standardWidth(AnalyticsPanel panel, bool windows) =>
      switch (panel) {
        AnalyticsPanel.completion || AnalyticsPanel.adherence =>
          windows ? PanelWidth.wide : PanelWidth.single,
        AnalyticsPanel.reports => PanelWidth.single,
        _ => PanelWidth.full,
      };

  static List<AnalyticsTile> overviewDefaults({bool windows = false}) => [
    for (final panel in [
      AnalyticsPanel.completion,
      AnalyticsPanel.adherence,
      AnalyticsPanel.board,
      AnalyticsPanel.performance,
    ])
      (panel: panel, width: standardWidth(panel, windows)),
  ];

  static bool _previousDefault(List<AnalyticsTile> tiles) =>
      tiles.map((tile) => tile.panel).toList().join(',') ==
      [
        AnalyticsPanel.completion,
        AnalyticsPanel.adherence,
        AnalyticsPanel.completedTrend,
        AnalyticsPanel.performance,
      ].join(',');

  static bool _legacyDefault(List<AnalyticsTile> tiles) {
    final legacy = defaults();
    return tiles.length == legacy.length &&
        tiles.indexed.every((entry) => entry.$2 == legacy[entry.$1]);
  }

  static List<AnalyticsTile> _currentOverview(
    List<Object?> raw, {
    bool legacy = false,
    required bool windows,
  }) {
    final stored = _tiles(raw);
    final tiles = activeOverview(stored);
    final oldDefaults = [
      AnalyticsPanel.completion,
      AnalyticsPanel.adherence,
      AnalyticsPanel.perfect,
      AnalyticsPanel.board,
      AnalyticsPanel.performance,
    ];
    final knownDefault =
        stored.length == oldDefaults.length &&
        stored.indexed.every(
          (entry) => entry.$2.panel == oldDefaults[entry.$1],
        );
    return knownDefault ||
            _previousDefault(tiles) ||
            (legacy && _legacyDefault(stored))
        ? overviewDefaults(windows: windows)
        : tiles;
  }

  static List<String> orderedIds(
    List<AnalyticsTile> panels,
    List<WidgetPlacement> widgets,
    List<String> savedOrder,
  ) {
    final remaining = {
      for (final panel in panels) 'panel:${panel.panel.name}',
      for (final widget in widgets) 'widget:${widget.id}',
    };
    return [
      for (final id in savedOrder)
        if (remaining.remove(id)) id,
      ...remaining,
    ];
  }

  static void insertNewWidget(
    List<String> order,
    String id,
    List<AnalyticsTile> visiblePanels,
  ) {
    final panels = {
      for (final tile in visiblePanels)
        if (overviewDefaults().any((standard) => standard.panel == tile.panel))
          'panel:${tile.panel.name}',
    };
    final key = 'widget:$id';
    order.remove(key);
    order.insert(order.lastIndexWhere(panels.contains) + 1, key);
  }

  static const generalPanels = [
    AnalyticsPanel.completion,
    AnalyticsPanel.completedTrend,
    AnalyticsPanel.adherence,
    AnalyticsPanel.performance,
    AnalyticsPanel.board,
    AnalyticsPanel.reports,
  ];

  static const _summaryPanels = [
    AnalyticsPanel.completion,
    AnalyticsPanel.adherence,
  ];

  static Iterable<AnalyticsPanel> _activePanels(
    AnalyticsPanel panel,
    Set<AnalyticsPanel> present,
  ) => switch (panel) {
    AnalyticsPanel.metrics => _summaryPanels.where(
      (item) => !present.contains(item),
    ),
    AnalyticsPanel.trend
        when !present.contains(AnalyticsPanel.completedTrend) =>
      const [AnalyticsPanel.completedTrend],
    _ when generalPanels.contains(panel) => [panel],
    _ => const [],
  };

  static List<AnalyticsTile> activeOverview(List<AnalyticsTile> layout) {
    final present = layout.map((tile) => tile.panel).toSet();
    return [
      for (final tile in layout)
        for (final panel in _activePanels(tile.panel, present))
          (
            panel: panel,
            width: tile.panel == AnalyticsPanel.metrics
                ? PanelWidth.single
                : tile.width,
          ),
    ];
  }

  Future<List<AnalyticsTile>> layout() async {
    final raw = await _read('layout');
    return raw == null ? defaults() : _tiles(raw);
  }

  String overviewKey(bool windows) =>
      windows ? 'overview.windows.v1' : 'overview.android.v1';

  Future<({List<AnalyticsTile> tiles, bool legacy})> overview(
    bool windows,
  ) async {
    final current = await _read(overviewKey(windows));
    if (current != null) {
      return (
        tiles: _currentOverview(current, windows: windows),
        legacy: false,
      );
    }
    final old = await _read('layout');
    return old == null
        ? (tiles: overviewDefaults(windows: windows), legacy: false)
        : (
            tiles: _currentOverview(old, legacy: true, windows: windows),
            legacy: true,
          );
  }

  Future<bool> hasLegacyOverview() async => await _read('layout') != null;

  String todayOrderKey(bool windows) => 'today.order.${platformName(windows)}';

  Future<List<String>> todayOrder(bool windows) async =>
      (await _read(todayOrderKey(windows)) ?? []).whereType<String>().toList();

  Future<void> saveTodayOrder(bool windows, List<String> order) =>
      _save(todayOrderKey(windows), order);

  String overviewOrderKey(bool windows) =>
      'overview.order.${platformName(windows)}';

  Future<List<String>> overviewOrder(bool windows) async {
    var raw = (await _read(overviewOrderKey(windows)) ?? [])
        .whereType<String>();
    const previousChart = {'panel:completedTrend', 'panel:trend'};
    if (raw.any(previousChart.contains)) {
      final current = await _read(overviewKey(windows));
      final stored = current ?? await _read('layout');
      if (stored != null) {
        final tiles = _tiles(stored);
        if (_previousDefault(activeOverview(tiles)) ||
            (current == null && _legacyDefault(tiles))) {
          raw = raw.map(
            (id) => previousChart.contains(id) ? 'panel:board' : id,
          );
        }
      }
    }
    final labels = {
      for (final panel in AnalyticsPanel.values) 'panel:${panel.name}': panel,
    };
    final present = raw
        .map((id) => labels[id])
        .whereType<AnalyticsPanel>()
        .toSet();
    return [
      for (final id in raw)
        if (labels[id] case final panel?)
          for (final active in _activePanels(panel, present))
            'panel:${active.name}'
        else
          id,
    ];
  }

  Future<void> saveOverviewOrder(bool windows, List<String> order) =>
      _save(overviewOrderKey(windows), order);

  Future<void> saveOverview(bool windows, List<AnalyticsTile> layout) =>
      _save(overviewKey(windows), [
        for (final tile in layout)
          {'panel': tile.panel.name, 'width': tile.width.name},
      ]);

  String hiddenPanelKey(bool windows) =>
      'overview.hidden.${platformName(windows)}';

  Future<List<AnalyticsTile>> hiddenPanels(bool windows) async =>
      activeOverview(_tiles(await _read(hiddenPanelKey(windows)) ?? []));

  Future<void> saveHiddenPanels(bool windows, List<AnalyticsTile> layout) =>
      _save(hiddenPanelKey(windows), [
        for (final tile in layout)
          {'panel': tile.panel.name, 'width': tile.width.name},
      ]);

  static List<AnalyticsTile> _tiles(List<Object?> raw) {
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

  static String platformName(bool windows) => windows ? 'windows' : 'android';

  Future<List<AnalyticsWidgetDefinition>> definitions() async => [
    for (final item in await _read('widget.definitions') ?? [])
      if (AnalyticsWidgetDefinition.parse(item)
          case final AnalyticsWidgetDefinition definition)
        definition,
  ];

  Future<List<AnalyticsWidgetDefinition>> todayDefinitions() async => [
    ...await definitions(),
    for (final goal in await GoalRepository(db).read())
      goalPlacementDefinition(goal),
  ];

  Future<AnalyticsWidgetDefinition?> _withoutMissingTrackers(
    AnalyticsWidgetDefinition definition,
  ) async {
    final ids = {
      if (definition.sourceId.startsWith('tracker:'))
        definition.sourceId.substring(8),
      ?definition.compareTrackerId,
      for (final row in definition.comparisonMetrics)
        if (row.sourceId.startsWith('tracker:')) row.sourceId.substring(8),
    };
    AnalyticsWidgetDefinition? result = definition;
    for (final id in ids) {
      final tracker = await db
          .customSelect(
            'SELECT id FROM trackers WHERE id = ? AND deleted = 0',
            variables: [Variable(id)],
          )
          .getSingleOrNull();
      if (tracker == null) result = result?.withoutTracker(id);
    }
    return result;
  }

  Future<void> putDefinition(AnalyticsWidgetDefinition definition) async {
    final raw = await _read('widget.definitions') ?? [];
    await _save('widget.definitions', [
      for (final item in raw.whereType<Map>())
        if (item['id'] != definition.id) item,
      definition.toJson(),
    ]);
  }

  String placementsKey(bool windows) =>
      'widget.placements.${platformName(windows)}';

  Future<List<WidgetPlacement>> placements(bool windows) async => [
    for (final item in await _read(placementsKey(windows)) ?? [])
      if (WidgetPlacement.parse(item) case final WidgetPlacement placement)
        placement,
  ];

  Future<void> savePlacements(bool windows, List<WidgetPlacement> placements) =>
      _save(placementsKey(windows), [
        for (final placement in placements) placement.toJson(),
      ]);

  static List<WidgetPlacement> visiblyPlace(
    List<WidgetPlacement> current,
    AnalyticsWidgetDefinition definition, {
    required bool visible,
  }) => [
    for (final placement in current)
      if (placement.id == definition.id)
        placement.copyWith(hidden: !visible)
      else
        placement,
    if (visible && !current.any((placement) => placement.id == definition.id))
      WidgetPlacement.forDefinition(definition),
  ];

  Future<List<WidgetPlacement>> setWidgetVisibility(
    bool windows,
    AnalyticsWidgetDefinition definition, {
    required bool visible,
  }) => db.transaction(() async {
    final next = visiblyPlace(
      await placements(windows),
      definition,
      visible: visible,
    );
    await savePlacements(windows, next);
    return next;
  });

  Future<WidgetRemoval?> removeWidgets(
    bool windows,
    Set<String> ids, {
    bool removeToday = false,
    bool deleteSource = false,
  }) async {
    final result = await _removeWidgets(
      windows,
      ids,
      removeToday: removeToday,
      deleteSource: deleteSource,
    );
    if (result?.removedPins.isNotEmpty == true) notifyPinsChanged();
    return result;
  }

  Future<WidgetRemoval?> _removeWidgets(
    bool windows,
    Set<String> ids, {
    required bool removeToday,
    required bool deleteSource,
  }) => db.transaction(() async {
    final before = {
      for (final platform in [windows, !windows])
        platform: await placements(platform),
    };
    final current = before[windows]!;
    final other = before[!windows]!;
    final removed = current
        .where((item) => ids.contains(item.id) && !item.hidden)
        .map((item) => item.id)
        .toSet();
    if (removed.isEmpty) return null;
    final allPins = await pins();
    final removedPins = removeToday
        ? allPins.where((pin) => removed.contains(pin.definitionId)).toList()
        : <ChartPin>[];
    final remaining = allPins.where((pin) => !removedPins.contains(pin));
    final pinned = remaining.map((pin) => pin.definitionId).toSet();
    if (removedPins.isNotEmpty) await savePins(remaining.toList());
    final live = other
        .where((item) => !item.hidden)
        .map((item) => item.id)
        .toSet();
    final orphaned = (await definitions())
        .where(
          (definition) =>
              definition.linkedGoal == null &&
              removed.contains(definition.id) &&
              !pinned.contains(definition.id) &&
              (deleteSource || !live.contains(definition.id)),
        )
        .toList();
    final orphanIds = orphaned.map((definition) => definition.id).toSet();
    final order = await overviewOrder(windows);
    await savePlacements(
      windows,
      current.where((item) => !removed.contains(item.id)).toList(),
    );
    await saveOverviewOrder(windows, [
      for (final item in order)
        if (!removed.any((id) => item == 'widget:$id')) item,
    ]);
    if (orphanIds.isNotEmpty) await deleteWidgets(orphanIds);
    return WidgetRemoval(
      before,
      {windows: removed, !windows: orphanIds},
      orphaned,
      order,
      windows,
      removedPins,
    );
  });

  Future<bool> undoWidgetRemoval(WidgetRemoval removal) async {
    final restored = await _undoWidgetRemoval(removal);
    if (restored && removal.removedPins.isNotEmpty) notifyPinsChanged();
    return restored;
  }

  Future<bool> _undoWidgetRemoval(WidgetRemoval removal) =>
      db.transaction(() async {
        final current = await definitions();
        final known = current.map((item) => item.id).toSet();
        for (final definition in removal.definitions) {
          final key = definition.presetKey;
          if (key != null &&
              current.any(
                (item) => item.id != definition.id && item.presetKey == key,
              )) {
            return false;
          }
        }
        for (final definition in removal.definitions) {
          if (known.contains(definition.id)) continue;
          final available = await _withoutMissingTrackers(definition);
          if (available == null) continue;
          known.add(available.id);
          await putDefinition(available);
        }
        final pinsBeforeUndo = await pins();
        for (final pin in removal.removedPins) {
          if (known.contains(pin.definitionId) &&
              !pinsBeforeUndo.any(
                (item) =>
                    item.id == pin.id ||
                    (item.definitionId == pin.definitionId &&
                        item.platform == pin.platform),
              )) {
            pinsBeforeUndo.add(pin);
          }
        }
        if (removal.removedPins.isNotEmpty) await savePins(pinsBeforeUndo);
        var restored = false;
        for (final entry in removal.removed.entries) {
          final next = await placements(entry.key);
          for (final (index, item) in removal.before[entry.key]!.indexed) {
            if (entry.value.contains(item.id) &&
                known.contains(item.id) &&
                !next.any((placement) => placement.id == item.id)) {
              next.insert(index.clamp(0, next.length), item);
              restored = true;
            }
          }
          await savePlacements(entry.key, next);
        }
        final order = await overviewOrder(removal.windows);
        for (final (index, key) in removal.order.indexed) {
          if (removal.removed[removal.windows]!.any(
                (id) => key == 'widget:$id' && known.contains(id),
              ) &&
              !order.contains(key)) {
            order.insert(index.clamp(0, order.length), key);
          }
        }
        await saveOverviewOrder(removal.windows, order);
        return restored;
      });

  Future<void> addPreset(bool windows, AnalyticsWidgetDefinition candidate) =>
      db.transaction(() async {
        final existing = (await definitions())
            .where((item) => item.presetKey == candidate.presetKey)
            .firstOrNull;
        if (existing == null) await putDefinition(candidate);
        await setWidgetVisibility(
          windows,
          existing ?? candidate,
          visible: true,
        );
      });

  Future<void> saveWidget(
    AnalyticsWidgetDefinition definition, {
    bool? placeOnWindows,
    ChartPin? pin,
    WidgetPlacement? updatePlacement,
    bool? placementOnWindows,
    bool? unpinOnWindows,
  }) async {
    await db.transaction(() async {
      if (definition.linkedGoal == null) await putDefinition(definition);
      if (placeOnWindows != null) {
        final current = await placements(placeOnWindows);
        if (!current.any((placement) => placement.id == definition.id)) {
          final visible = (await overview(placeOnWindows)).tiles;
          final order = orderedIds(
            [...visible, ...await hiddenPanels(placeOnWindows)],
            current,
            await overviewOrder(placeOnWindows),
          );
          insertNewWidget(order, definition.id, visible);
          await savePlacements(placeOnWindows, [
            WidgetPlacement.forDefinition(definition),
            ...current,
          ]);
          await saveOverviewOrder(placeOnWindows, order);
        }
      }
      if (updatePlacement != null && placementOnWindows != null) {
        final current = await placements(placementOnWindows);
        await savePlacements(placementOnWindows, [
          for (final item in current)
            if (item.id == updatePlacement.id)
              item.withPeriod(
                updatePlacement.period,
                updatePlacement.range,
                followPage: updatePlacement.followPage,
              )
            else
              item,
        ]);
      }
      if (pin != null) await _putPin(pin);
      if (unpinOnWindows != null) {
        await removeTodayPins(
          unpinOnWindows,
          (item) => item.definitionId == definition.id,
          retainDefinitions: true,
        );
      }
    });
    if (pin != null || unpinOnWindows != null) notifyPinsChanged();
  }

  Future<ChartPin?> pinFor(String id, bool windows) async => (await pins())
      .where((pin) => pin.definitionId == id && pin.onPlatform(windows))
      .firstOrNull;

  Future<void> setTodayPin(
    AnalyticsWidgetDefinition definition,
    bool windows, {
    required bool pinned,
    ChartPin? placement,
  }) async {
    await db.transaction(() async {
      if (pinned) {
        final existing = await pinFor(definition.id, windows);
        if (existing == null || placement != null) {
          await _putPin(placement ?? ChartPin.forWidget(definition, windows));
        }
      } else {
        await removeTodayPins(
          windows,
          (pin) => pin.definitionId == definition.id,
          retainDefinitions: true,
        );
      }
    });
    notifyPinsChanged();
  }

  Future<void> _putPin(ChartPin pin) async {
    final current = await pins();
    final index = current.indexWhere(
      (item) =>
          item.id == pin.id ||
          (pin.definitionId != null &&
              item.definitionId == pin.definitionId &&
              (item.platform == null || item.platform == pin.platform)),
    );
    if (index < 0) {
      current.insert(0, pin);
    } else {
      current[index] = pin;
    }
    await savePins(current);
  }

  Future<void> unpinWidget(String id, bool windows) async {
    await removeTodayPins(
      windows,
      (pin) => pin.definitionId == id,
      retainDefinitions: true,
    );
    notifyPinsChanged();
  }

  Future<void> unpinCard(String pinId, bool windows) async {
    await removeTodayPins(
      windows,
      (pin) => pin.id == pinId,
      retainDefinitions: true,
    );
    notifyPinsChanged();
  }

  Future<void> removeTodayPins(
    bool windows,
    bool Function(ChartPin) matches, {
    bool retainDefinitions = false,
  }) => db.transaction(() async {
    final removed = <String>{};
    final remaining = <ChartPin>[];
    for (final pin in await pins()) {
      if (!pin.onPlatform(windows) || !matches(pin)) {
        remaining.add(pin);
        continue;
      }
      if (pin.definitionId case final id?) removed.add(id);
      if (pin.platform == null) {
        remaining.add(pin.copyWith(platform: platformName(!windows)));
      }
    }
    await savePins(remaining);
    if (!retainDefinitions) await deleteOrphanedWidgets(removed);
  });

  Future<void> deleteOrphanedWidgets(Set<String> candidates) async {
    if (candidates.isEmpty) return;
    final retained = {
      for (final pin in await pins()) pin.definitionId,
      for (final windows in [false, true])
        for (final placement in await placements(windows))
          if (!placement.hidden) placement.id,
    };
    final ids = (await definitions())
        .map((definition) => definition.id)
        .where((id) => candidates.contains(id) && !retained.contains(id))
        .toSet();
    if (ids.isNotEmpty) await deleteWidgets(ids);
  }

  Future<void> deleteWidgets(Set<String> ids) async {
    await _save('widget.definitions', [
      for (final item
          in (await _read('widget.definitions') ?? []).whereType<Map>())
        if (!ids.contains(item['id'])) item,
    ]);
    await savePins([
      for (final pin in await pins())
        if (!ids.contains(pin.definitionId)) pin,
    ]);
    for (final windows in [false, true]) {
      await savePlacements(windows, [
        for (final placement in await placements(windows))
          if (!ids.contains(placement.id)) placement,
      ]);
      await saveOverviewOrder(windows, [
        for (final key in await overviewOrder(windows))
          if (!ids.any((id) => key == 'widget:$id')) key,
      ]);
    }
  }

  Future<List<ChartPin>> pins() async => [
    for (final item in await _read('pins') ?? [])
      if (ChartPin.parse(item) case final ChartPin pin) pin,
  ];

  Future<void> savePins(List<ChartPin> pins) =>
      _save('pins', pins.map((pin) => pin.toJson()).toList());
  Future<void> addPin(ChartPin pin) => db.transaction(() async {
    await savePins([pin, ...await pins()]);
  });
}
