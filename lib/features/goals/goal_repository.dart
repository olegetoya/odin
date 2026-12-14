import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../../core/persistence/database.dart';
import '../insights/analytics_config.dart';
import '../insights/analytics_widget.dart';
import '../insights/statistics.dart';
import '../today/dashboard_layout.dart';
import '../reviews/review_facts.dart';
import '../reviews/review_repository.dart';
import '../tasks/task_repository.dart';
import '../trackers/tracker_repository.dart';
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
    ChartPin? todayPlacement,
    bool place = false,
    bool requireExisting = false,
  }) async {
    await db.transaction(
      () => _store(
        goal,
        windows: windows,
        todayPin: todayPin,
        todayPlacement: todayPlacement,
        place: place,
        requireExisting: requireExisting,
      ),
    );
    changes.value++;
  }

  Future<void> _store(
    Goal goal, {
    bool? windows,
    bool? todayPin,
    ChartPin? todayPlacement,
    bool place = false,
    bool requireExisting = false,
  }) async {
    final goals = await read();
    final current = goals.where((item) => item.id == goal.id).firstOrNull;
    if (current?.archived == true || (requireExisting && current == null)) {
      return;
    }
    await _write(
      current == null
          ? goal
          : goal.update({'achievedAt': current.achievedAt?.toIso8601String()}),
    );
    if (windows == null) return;
    if (place && current == null) {
      for (final platform in [windows, !windows]) {
        final layout = await placements(platform);
        final known = {for (final item in layout) item.id};
        await _savePlacements(platform, [
          WidgetPlacement(id: goal.id, width: PanelWidth.full),
          ...layout.where((item) => item.id != goal.id),
          // Older active goals may have been displayed without an explicit placement.
          for (final other in goals)
            if (!other.archived && !known.contains(other.id))
              WidgetPlacement(id: other.id, width: PanelWidth.full),
        ]);
      }
    }
    if (todayPin != null) {
      await _config.setTodayPin(
        goalPlacementDefinition(goal),
        windows,
        pinned: todayPin,
        placement: todayPlacement,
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

  Future<void> archive(
    Goal goal,
    Statistics stats,
    DateTime now, {
    bool keepToday = true,
  }) async {
    await db.transaction(() async {
      final current = (await read())
          .where((item) => item.id == goal.id)
          .firstOrNull;
      if (current == null || current.archived) return;
      final reviewed = current.reconcile(stats, now);
      await _write(
        reviewed.archived
            ? reviewed
            : reviewed.archive(reviewed.evaluate(stats), now),
      );
      await _unplace(goal.id);
      if (!keepToday) {
        await _config.savePins([
          for (final pin in await _config.pins())
            if (pin.definitionId != goal.id) pin,
        ]);
      }
    });
    changes.value++;
  }

  Future<bool> delete(
    String id,
    DateTime now, {
    required bool archived,
    Set<String>? confirmedPins,
  }) async {
    final deleted = await db.transaction(() async {
      final current = (await read()).where((goal) => goal.id == id).firstOrNull;
      if (current == null || current.archived != archived) return false;
      if (confirmedPins != null) {
        final linked = (await _config.pins())
            .where((pin) => pin.definitionId == id)
            .map((pin) => pin.id)
            .toSet();
        if (!setEquals(linked, confirmedPins)) return false;
      } else if (!current.archived) {
        final facts = ReviewFacts(
          await TaskRepository(db).read(),
          await TrackerRepository(db).read(),
          await ReviewRepository(db).read(),
        );
        if (current.wasUsed(Statistics(facts, now))) return false;
      }
      await _delete(id);
      return true;
    });
    if (deleted) changes.value++;
    return deleted;
  }

  Future<Future<bool> Function()> create(
    Goal goal, {
    required bool windows,
    required bool todayPin,
    ChartPin? todayPlacement,
  }) async {
    Future<String> footprint() async => jsonEncode([
      for (final platform in [windows, !windows])
        [
          for (final item in await placements(platform))
            if (item.id == goal.id) item.toJson(),
        ],
      [
        for (final pin in await _config.pins())
          if (pin.definitionId == goal.id) pin.toJson(),
      ],
    ]);

    final created = await db.transaction(() async {
      if ((await read()).any((item) => item.id == goal.id)) {
        throw StateError('Goal already exists');
      }
      await _store(
        goal,
        windows: windows,
        place: !goal.archived,
        todayPin: todayPin,
        todayPlacement: todayPlacement,
      );
      return footprint();
    });
    changes.value++;

    return () => db.transaction(() async {
      final current = (await read())
          .where((item) => item.id == goal.id)
          .firstOrNull;
      if (current == null ||
          jsonEncode(current.toJson()) != jsonEncode(goal.toJson()) ||
          await footprint() != created) {
        return false;
      }
      await _delete(goal.id);
      return true;
    });
  }

  /// Called within the transaction that removes a tracker.
  Future<void> removeTrackerSource(String sourceId) async {
    for (final goal in await read()) {
      if (goal.sourceId != sourceId) continue;
      if (goal.archived && goal.finalResult != null) {
        await _write(goal.update({'source': null}));
      } else {
        await _delete(goal.id);
      }
    }
  }

  Future<void> _delete(String id) async {
    await db.customStatement('DELETE FROM goals WHERE id = ?', [id]);
    await _unplace(id);
    await _config.deleteWidgets({id});
  }

  Future<void> _unplace(String id) async {
    for (final windows in [false, true]) {
      await _savePlacements(
        windows,
        (await placements(windows)).where((item) => item.id != id).toList(),
      );
    }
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
    List<({Goal goal, bool today, ChartPin? placement})> additions = const [],
  }) async {
    await db.transaction(() async {
      for (final addition in additions) {
        await _store(
          addition.goal,
          windows: windows,
          place: !addition.goal.archived,
          todayPin: addition.today,
          todayPlacement: addition.placement,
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
      sourceId: goal.sourceId ?? '',
      view: WidgetView.goal,
      measure: goal.measure,
      title: goal.title,
      linkedGoal: goal,
    );
