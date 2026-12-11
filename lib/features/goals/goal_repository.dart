import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../../core/persistence/database.dart';
import '../insights/analytics_config.dart';
import '../insights/analytics_widget.dart';
import '../insights/charts.dart';
import '../insights/statistics.dart';
import '../today/dashboard_layout.dart';
import 'goal.dart';

class GoalRepository {
  const GoalRepository(this.db);
  final OdinDatabase db;

  static final _changes = Expando<ValueNotifier<int>>();
  ValueNotifier<int> get changes => _changes[db] ??= ValueNotifier(0);
  AnalyticsConfig get _config => AnalyticsConfig(db);

  Future<List<Goal>> read() async => [
    for (final row
        in await db.customSelect('SELECT data FROM goals ORDER BY rowid').get())
      ?Goal.parse(jsonDecode(row.read<String>('data'))),
  ];

  Future<void> _write(Goal goal) => db.customStatement(
    'INSERT INTO goals(id, data) VALUES (?, ?) ON CONFLICT(id) DO UPDATE SET data = excluded.data',
    [goal.id, jsonEncode(goal.toJson())],
  );

  Future<void> save(
    Goal goal, {
    bool? windows,
    bool? todayPin,
    bool? statisticsPin,
    bool place = false,
  }) async {
    await db.transaction(
      () => _store(
        goal,
        windows: windows,
        todayPin: todayPin,
        statisticsPin: statisticsPin,
        place: place,
      ),
    );
    changes.value++;
  }

  Future<void> _store(
    Goal goal, {
    bool? windows,
    bool? todayPin,
    bool? statisticsPin,
    bool place = false,
  }) async {
    final current = (await read())
        .where((item) => item.id == goal.id)
        .firstOrNull;
    if (current?.archived == true) return;
    await _write(
      current == null
          ? goal
          : goal.update({'achievedAt': current.achievedAt?.toIso8601String()}),
    );
    if (windows == null) return;
    if (place) {
      final layout = await placements(windows);
      if (!layout.any((item) => item.id == goal.id)) {
        await _savePlacements(windows, [
          ...layout,
          WidgetPlacement(id: goal.id, width: PanelWidth.full),
        ]);
      }
    }
    if (todayPin != null) {
      final platform = AnalyticsConfig.platformName(windows);
      final pins = await _config.pins();
      final index = pins.indexWhere(
        (pin) =>
            pin.definitionId == goal.id &&
            (pin.platform == null || pin.platform == platform),
      );
      if (todayPin && index == -1) {
        await _config.addPin(
          ChartPin(
            definitionId: goal.id,
            platform: platform,
            period: StatsPeriod.all,
            chart: ChartKind.line,
            width: PanelWidth.wide,
          ),
        );
      } else if (!todayPin && index >= 0) {
        pins.removeAt(index);
        await _config.savePins(pins);
      }
    }
    if (statisticsPin != null) {
      await _config.setWidgetVisibility(
        windows,
        goalPlacementDefinition(goal),
        visible: statisticsPin,
      );
    }
  }

  Future<void> reconcile(Statistics stats, DateTime now) async {
    var changed = false;
    await db.transaction(() async {
      for (final goal in await read()) {
        final source = resolveWidgetSource(stats, goal.sourceId);
        final applicable =
            source != null &&
            goalTemplates(source).any((item) => item.measure == goal.measure) &&
            (!goal.upper || goalAllowsUpper(source, goal.measure));
        final reviewed =
            !goal.archived &&
                !applicable &&
                goal.legacyReason == null &&
                source != null
            ? goal.update({
                'legacyReason': 'This saved calculation is no longer available for new goals.',
              })
            : goal;
        final next = reviewed.reconcile(stats, now);
        if (identical(next, goal)) continue;
        await _write(next);
        if (next.archived) await _unplace(next.id);
        changed = true;
      }
    });
    if (changed) changes.value++;
  }

  Future<void> archive(Goal goal, Statistics stats, DateTime now) async {
    await db.transaction(() async {
      final current = (await read())
          .where((item) => item.id == goal.id)
          .firstOrNull;
      if (current == null || current.archived) return;
      await _write(current.archive(current.evaluate(stats), now));
      await _unplace(goal.id);
    });
    changes.value++;
  }

  Future<void> _unplace(String id) async {
    for (final windows in [false, true]) {
      await _savePlacements(
        windows,
        (await placements(windows)).where((item) => item.id != id).toList(),
      );
      await _config.savePlacements(
        windows,
        (await _config.placements(windows))
            .where((item) => item.id != id)
            .toList(),
      );
      await _config.saveOverviewOrder(
        windows,
        (await _config.overviewOrder(windows))
            .where((item) => item != 'widget:$id')
            .toList(),
      );
    }
    await _config.savePins(
      (await _config.pins()).where((item) => item.definitionId != id).toList(),
    );
  }

  Future<List<WidgetPlacement>> placements(bool windows) async {
    final row = await db
        .customSelect(
          'SELECT value FROM analytics_preferences WHERE name = ?',
          variables: [Variable(_layoutKey(windows))],
        )
        .getSingleOrNull();
    if (row == null) return [];
    final stored = row.read<String>('value');
    final items = [
      for (final raw in jsonDecode(stored) as List) ?WidgetPlacement.parse(raw),
    ];
    final normalized = items.map(_fullWidth).toList();
    if (items.any((item) => item.width != PanelWidth.full || item.hidden)) {
      await db.customStatement(
        'UPDATE analytics_preferences SET value = ? WHERE name = ? AND value = ?',
        [
          jsonEncode(normalized.map((item) => item.toJson()).toList()),
          _layoutKey(windows),
          stored,
        ],
      );
    }
    return normalized;
  }

  static WidgetPlacement _fullWidth(WidgetPlacement item) =>
      item.copyWith(width: PanelWidth.full, hidden: false);

  String _layoutKey(bool windows) =>
      'goals.placements.${AnalyticsConfig.platformName(windows)}';

  Future<void> _savePlacements(
    bool windows,
    List<WidgetPlacement> items,
  ) => db.customStatement(
    'INSERT OR REPLACE INTO analytics_preferences(name, value) VALUES (?, ?)',
    [
      _layoutKey(windows),
      jsonEncode(items.map((item) => _fullWidth(item).toJson()).toList()),
    ],
  );

  Future<void> savePlacements(
    bool windows,
    List<WidgetPlacement> items, {
    List<({Goal goal, bool today, bool statistics})> additions = const [],
  }) async {
    await db.transaction(() async {
      for (final addition in additions) {
        await _store(
          addition.goal,
          windows: windows,
          todayPin: addition.today,
          statisticsPin: addition.statistics,
        );
      }
      final active = {
        for (final goal in await read())
          if (!goal.archived) goal.id,
      };
      await _savePlacements(
        windows,
        items.where((item) => active.contains(item.id)).toList(),
      );
    });
    changes.value++;
  }
}

AnalyticsWidgetDefinition goalPlacementDefinition(Goal goal) =>
    AnalyticsWidgetDefinition(
      id: goal.id,
      sourceId: goal.sourceId,
      view: WidgetView.goal,
      measure: goal.measure,
      title: goal.title,
      linkedGoal: goal,
    );
