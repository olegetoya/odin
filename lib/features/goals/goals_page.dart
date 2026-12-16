import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show TableUpdate, TableUpdateQuery;

import '../../app/adaptive_card_layout.dart';
import '../../app/layout_card_actions.dart';

import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';
import '../../app/entity_dialogs.dart';
import '../../app/layout.dart';
import '../../app/page_controls.dart';
import '../../app/undo.dart';
import '../../app/sticky_disclosure.dart';
import '../../core/day.dart';
import '../insights/analytics_config.dart';
import '../insights/analytics_widget.dart';
import '../insights/statistics.dart';
import '../insights/widget_gallery.dart';
import 'goal.dart';
import 'goal_card.dart';
import 'goal_editor.dart';
import 'goal_repository.dart';

class GoalsSection extends StatefulWidget {
  const GoalsSection(
    this.repository,
    this.stats,
    this.now, {
    this.onCustomize,
    this.canCustomize,
    super.key,
  });
  final GoalRepository repository;
  final Statistics stats;
  final DateTime now;
  final VoidCallback? onCustomize;
  final bool Function()? canCustomize;

  @override
  State<GoalsSection> createState() => GoalsSectionState();
}

class GoalsSectionState extends State<GoalsSection> {
  GoalRepository get repository => widget.repository;
  Statistics get stats => widget.stats;
  bool get windows => OdinLayout.windows;
  List<Goal> goals = [];
  List<ChartPin> pins = [];
  AnalyticsConfig get config => AnalyticsConfig(repository.db);
  List<WidgetPlacement> placements = [];
  List<WidgetPlacement>? draft;
  bool busy = false;
  bool ready = false;
  final pending = <String, ({Goal goal, Set<String> pins, bool? keep})>{};
  final reset =
      LayoutDraft<
        ({
          List<WidgetPlacement> order,
          Map<String, ({Goal goal, Set<String> pins, bool? keep})> pending,
        })
      >();
  bool showArchived = false;
  bool showMore = false;
  final activeLayout = GlobalKey();
  late Future<void> loading;
  late final StreamSubscription<Set<TableUpdate>> _changes;
  var _loadRevision = 0;

  @override
  void initState() {
    super.initState();
    loading = _load();
    _changes = repository.db
        .tableUpdates(
          const TableUpdateQuery.allOf([
            TableUpdateQuery.onTableName(GoalRepository.table),
            TableUpdateQuery.onTableName(AnalyticsConfig.pinMetadata),
          ]),
        )
        .listen((_) => _refresh());
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        ready = false;
        loading = _load();
      });
    }
  }

  Future<void> _load() async {
    final revision = ++_loadRevision;
    final (definitions, layout, savedPins) = await (
      repository.read(),
      repository.placements(windows),
      config.pins(),
    ).wait;
    if (!mounted || revision != _loadRevision) return;
    setState(() {
      if (draft case final pending?) {
        final added = layout.where(
          (item) =>
              !goals.any((goal) => goal.id == item.id) &&
              !pending.any((previous) => previous.id == item.id),
        );
        draft = [...added, ...pending];
      }
      goals = definitions;
      pins = savedPins;
      placements = _layout(definitions, layout);
      ready = true;
    });
  }

  List<WidgetPlacement> _layout(
    List<Goal> definitions,
    List<WidgetPlacement> layout,
  ) => [
    ...layout.where(
      (item) => definitions.any((goal) => goal.id == item.id && !goal.archived),
    ),
    for (final goal in definitions)
      if (!goal.archived && !layout.any((item) => item.id == goal.id))
        WidgetPlacement(id: goal.id, width: PanelWidth.full),
  ];

  List<WidgetPlacement> get current =>
      draft == null ? placements : _layout(goals, draft!);

  Future<void> _run(Future<void> Function() work) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await work();
      if (mounted) await loading;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update goals. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<CreationUndo?> _edit({
    Goal? existing,
    WidgetSource? source,
    WidgetMeasure? measure,
  }) async {
    CreationUndo? undo;
    final pin = existing == null
        ? null
        : await config.pinFor(existing.id, windows);
    if (!mounted) return null;
    final result = await editGoal(
      context,
      stats,
      existing: existing,
      source: source,
      measure: measure,
      todayPin: pin,
      placementWidth:
          current.where((item) => item.id == existing?.id).firstOrNull?.width ??
          PanelWidth.full,
      persist: existing != null
          ? null
          : (edit) async => undo = await repository.create(
              edit.goal.reconcile(stats, widget.now),
              windows: windows,
              todayPin: edit.today,
              todayPlacement: edit.placement,
            ),
    );
    if (!mounted || result == null) return null;
    if (existing != null) {
      await _run(() async {
        await repository.save(
          result.goal,
          windows: windows,
          place: true,
          todayPin: result.today,
          todayPlacement: result.placement,
          requireExisting: true,
        );
        await repository.reconcile(stats, widget.now);
      });
      return null;
    }
    return undo;
  }

  Future<void> _extend(Goal goal) async {
    final end = goal.end;
    if (end == null) return;
    final first = localDay(end, 1);
    final next = await pickDay(
      context,
      later(stats.today, first),
      'Extend goal',
      earliest: first,
    );
    if (!mounted || next == null) return;
    await _run(() async {
      await repository.save(
        goal.update({'end': dayKey(next)}),
        requireExisting: true,
      );
      await repository.reconcile(stats, widget.now);
    });
  }

  Future<void> openGallery() async {
    if (busy) return;
    try {
      await loading;
      if (!mounted) return;
      await showWidgetGallery(
        context,
        repository.db,
        goals: true,
        templates: _templates,
        create: _edit,
        refresh: () async => config.notifyPinsChanged(),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open goal gallery.')),
        );
      }
    }
  }

  GalleryEntry _template(WidgetSource source, GoalTemplate template) => (
    name: template.label,
    description: source.unit(template.measure),
    icon: Icons.adjust,
    value: null,
    added: false,
    presetKey: null,
    toggle: () => _edit(source: source, measure: template.measure),
    open: () => _edit(source: source, measure: template.measure),
  );

  GalleryTemplates _templates() => (
    active: [
      for (final tracker in stats.facts.trackers.trackers)
        if (tracker.archived == null &&
            goalTemplates(WidgetSource.tracker(tracker)).isNotEmpty)
          (
            id: tracker.id,
            name: tracker.title,
            description: tracker.kind.label,
            icon: tracker.icon,
            archived: false,
            presets: () => [
              for (final template in goalTemplates(
                WidgetSource.tracker(tracker),
              ))
                _template(WidgetSource.tracker(tracker), template),
            ],
          ),
    ],
    archived: [],
  );
  Widget _menu(Goal goal) {
    final status = goal.evaluate(stats).status;
    final pinned = pins.any(
      (pin) => pin.definitionId == goal.id && pin.onPlatform(windows),
    );
    return PopupMenuButton<String>(
      tooltip: 'Manage goal',
      enabled: !busy,
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'edit', child: Text('Edit goal')),
        PopupMenuItem(
          value: 'pin',
          child: Text(pinned ? 'Unpin from Today' : 'Pin to Today'),
        ),
        if (status == GoalStatus.expired)
          const PopupMenuItem(value: 'extend', child: Text('Extend deadline')),
        const PopupMenuItem(value: 'archive', child: Text('Archive')),
        PopupMenuItem(
          value: 'delete',
          child: Text(
            'Delete',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
      onSelected: (action) async {
        switch (action) {
          case 'edit':
            await _edit(existing: goal);
          case 'pin':
            await _run(
              () => config.setTodayPin(
                goalPlacementDefinition(goal),
                windows,
                pinned: !pinned,
              ),
            );
          case 'extend':
            await _extend(goal);
          case 'delete':
            await _delete(goal);
          case 'archive':
            await _archive(goal);
        }
      },
    );
  }

  Set<String> _linked(List<ChartPin> placements, Goal goal) => placements
      .where((pin) => pin.definitionId == goal.id)
      .map((pin) => pin.id)
      .toSet();

  Future<void> _archive(Goal goal, {bool defer = false}) async {
    final session = draft;
    final linked = _linked(await config.pins(), goal);
    if (!mounted || session != draft) return;
    final keep = linked.isNotEmpty
        ? await choosePinnedCardFate(context, entity: 'goal', action: 'Archive')
        : true;
    if (!mounted || keep == null || session != draft) return;
    if (defer) {
      setState(() => pending[goal.id] = (goal: goal, pins: linked, keep: keep));
    } else {
      await _run(
        () => repository.db.transaction(() async {
          await _checkPins(goal, linked);
          await repository.archive(goal, stats, widget.now, keepToday: keep);
        }),
      );
    }
  }

  Future<void> _checkPins(Goal goal, Set<String> expected) async {
    final linked = _linked(await config.pins(), goal);
    if (!linked.containsAll(expected) || !expected.containsAll(linked)) {
      throw StateError('Pinned cards changed. Confirm the goal action again.');
    }
  }

  Future<void> _delete(Goal goal, {bool defer = false}) async {
    final session = draft;
    final linked = _linked(await config.pins(), goal);
    if (!mounted || session != draft) return;
    final confirmed = await confirmEntityDeletion(
      context,
      entity: 'goal',
      permanent: goal.archived,
      consequences: linked.isNotEmpty
          ? 'This goal is pinned to Today. Deleting it will also remove its pinned card.'
          : null,
    );
    if (!mounted || !confirmed || session != draft) return;
    if (defer) {
      setState(() => pending[goal.id] = (goal: goal, pins: linked, keep: null));
    } else {
      await _run(() => _deleteConfirmed(goal, linked));
    }
  }

  Future<void> _deleteConfirmed(Goal goal, Set<String> linked) async {
    if (!await repository.delete(
      goal.id,
      widget.now,
      archived: goal.archived,
      confirmedPins: linked,
    )) {
      throw StateError('The goal changed before deletion.');
    }
  }

  bool get hasPendingActions => pending.isNotEmpty;

  Future<void> prepareCustomize() async {
    while (mounted) {
      final current = loading;
      try {
        await current;
      } catch (_) {
        if (identical(current, loading)) rethrow;
      }
      if (identical(current, loading)) return;
    }
  }

  void customize() => setState(() => draft = [...placements]);

  Future<void> saveLayout() async {
    if (draft == null) return;
    final next = current
        .where((item) => !pending.containsKey(item.id))
        .toList();
    String encoded(List<WidgetPlacement> items) =>
        jsonEncode(items.map((item) => item.toJson()).toList());
    if (pending.isEmpty && encoded(next) == encoded(placements)) return;
    await repository.db.transaction(() async {
      final currentGoals = pending.isEmpty
          ? const <Goal>[]
          : await repository.read();
      for (final item in pending.values) {
        if (item.keep case final keep?) {
          if (!currentGoals.any(
            (goal) => goal.id == item.goal.id && !goal.archived,
          )) {
            throw StateError('The goal changed before archiving.');
          }
          await _checkPins(item.goal, item.pins);
          await repository.archive(
            item.goal,
            stats,
            widget.now,
            keepToday: keep,
          );
        } else {
          await _deleteConfirmed(item.goal, item.pins);
        }
      }
      await repository.savePlacements(windows, next);
    });
  }

  void cancelLayout() => setState(() {
    draft = null;
    pending.clear();
    reset.clear();
  });

  void resetLayout() => setState(() {
    reset.reset((order: [...draft!], pending: {...pending}));
    draft = _layout(goals, []);
    pending.clear();
  });

  void undoReset() {
    final snapshot = reset.undoReset();
    if (snapshot == null) return;
    setState(() {
      draft = snapshot.order;
      pending
        ..clear()
        ..addAll(snapshot.pending);
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: loading,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.done &&
          snapshot.hasError) {
        return TextButton(
          onPressed: _refresh,
          child: const Text('Could not load goals. Retry'),
        );
      }
      final active = {
        for (final goal in goals)
          if (!goal.archived) goal.id: goal,
      };
      final archived = goals
          .where((goal) => goal.archived)
          .toList()
          .reversed
          .toList();
      final layout = current
          .where(
            (item) =>
                active.containsKey(item.id) && !pending.containsKey(item.id),
          )
          .toList();
      final cards = [
        for (final placement in layout)
          if (active[placement.id] case final goal?)
            LayoutCard(
              id: (kind: CardKind.goal, value: goal.id),
              title: goal.evaluate(stats).title,
              family: CardFamily.goal,
              width: placement.width,
              child: GoalCard(
                goal,
                stats,
                actions: _menu(goal),
                key: ValueKey(goal.id),
              ),
              action: layoutManagement((action) {
                switch (action) {
                  case LayoutEntityAction.archive:
                    _archive(goal, defer: true);
                  case LayoutEntityAction.delete:
                    _delete(goal, defer: true);
                }
              }),
            ),
      ];
      if (cards.isEmpty && archived.isEmpty && draft == null) {
        return const SizedBox.shrink();
      }
      Widget activeList(Iterable<LayoutCard> items) => AdaptiveCardLayout(
        items.toList(),
        key: activeLayout,
        editing: draft != null,
        enabled: !busy,
        enter: ready ? widget.onCustomize : null,
        canEnter: widget.canCustomize,
        resize: (id, width) => setState(() {
          draft = [
            for (final item in current)
              item.id == id.value ? item.copyWith(width: width) : item,
          ];
        }),
        reorder: (ids) => setState(() {
          final byId = {for (final item in current) item.id: item};
          draft = [
            for (final id in ids) byId[id.value]!,
            for (final id in pending.keys) ?byId[id],
          ];
        }),
      );
      void toggleMore() => setState(() => showMore = !showMore);
      return Padding(
        padding: const EdgeInsets.only(bottom: OdinLayout.gap),
        child: Column(
          spacing: OdinLayout.gap,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Goals', style: Theme.of(context).textTheme.titleLarge),
            if (draft == null && showMore && cards.length > 3)
              StickyDisclosure(
                body: activeList(cards),
                collapse: toggleMore,
                footer: (collapse) =>
                    DisclosureButton('Show less', true, collapse),
              )
            else ...[
              activeList(draft == null ? cards.take(3) : cards),
              if (draft == null && cards.length > 3)
                DisclosureButton(
                  'Show more (${cards.length - 3})',
                  false,
                  toggleMore,
                ),
            ],
            if (archived.isNotEmpty)
              ArchiveDisclosure(
                showArchived,
                toggle: () => setState(() => showArchived = !showArchived),
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: OdinLayout.gap,
                  children: [
                    for (final goal in archived)
                      GoalCard(goal, stats, key: ValueKey(goal.id)),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}
