import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';
import '../../app/entity_dialogs.dart';
import '../../app/layout.dart';
import '../../app/page_controls.dart';
import '../../app/obsidian.dart';
import '../../app/reorder_handle.dart';
import '../../app/undo.dart';
import '../../core/day.dart';
import '../insights/analytics_config.dart';
import '../insights/analytics_widget_editor.dart' show AnalyticsDialog;
import '../insights/analytics_widget.dart';
import '../insights/statistics.dart';
import '../insights/widget_gallery.dart';
import '../today/dashboard_layout.dart';
import 'goal.dart';
import 'goal_card.dart';
import 'goal_editor.dart';
import 'goal_repository.dart';

class GoalsPage extends StatefulWidget {
  const GoalsPage(
    this.repository,
    this.stats,
    this.now, {
    this.frame,
    super.key,
  });
  final GoalRepository repository;
  final Statistics stats;
  final DateTime now;
  final PageFrame? frame;

  @override
  State<GoalsPage> createState() => _GoalsPageState();
}

class _GoalsPageState extends State<GoalsPage> {
  GoalRepository get repository => widget.repository;
  Statistics get stats => widget.stats;
  bool get windows => OdinLayout.windows;
  List<Goal> goals = [];
  List<ChartPin> pins = [];
  AnalyticsConfig get config => AnalyticsConfig(repository.db);
  List<WidgetPlacement> placements = [];
  List<WidgetPlacement>? draft;
  final additions = <GoalEdit>[];
  bool busy = false;
  bool showArchived = false;
  late Future<void> loading;

  @override
  void initState() {
    super.initState();
    loading = _load();
    repository.changes.addListener(_refresh);
    config.pinChanges.addListener(_refresh);
  }

  @override
  void dispose() {
    repository.changes.removeListener(_refresh);
    config.pinChanges.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        loading = _load();
      });
    }
  }

  Future<void> _load() async {
    final (definitions, layout, savedPins) = await (
      repository.read(),
      repository.placements(windows),
      config.pins(),
    ).wait;
    if (!mounted) return;
    setState(() {
      goals = definitions;
      pins = savedPins;
      placements = _layout(definitions, layout);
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

  List<WidgetPlacement> get current => draft == null
      ? placements
      : _layout([...goals, ...additions.map((edit) => edit.goal)], draft!);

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
      persist: existing != null || draft != null
          ? null
          : (edit) => repository.save(
              edit.goal.reconcile(stats, widget.now),
              windows: windows,
              place: true,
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
    if (draft != null) setState(() => additions.add(result));
    return () async {
      if (mounted && draft != null && additions.contains(result)) {
        setState(() => additions.remove(result));
        return true;
      }
      return repository.undoCreation(result.goal);
    };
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

  Future<void> _gallery() async {
    await loading;
    if (!mounted) return;
    final undo = await showDialog<CreationUndo>(
      context: context,
      barrierDismissible: false,
      builder: (_) => WidgetGallery(
        goals: true,
        templates: _templates,
        createWidget: _edit,
      ),
    );
    if (mounted && undo != null) {
      await offerCreationUndo(context, 'Goal created', undo);
    }
  }

  GalleryEntry _template(WidgetSource source, GoalTemplate template) => (
    name: template.label,
    description: source.unit(template.measure),
    icon: Icons.adjust,
    value: null,
    added: false,
    toggle: () => _edit(source: source, measure: template.measure),
    open: () => _edit(source: source, measure: template.measure),
  );

  static const _generalSources = [
    GeneralSource.tasks,
    GeneralSource.taskRate,
    GeneralSource.perfect,
  ];

  Future<void> _standardGoals() async {
    final template =
        await showDialog<({WidgetSource source, WidgetMeasure measure})>(
          context: context,
          builder: (context) => AnalyticsDialog(
            title: 'Standard goal templates',
            width: 460,
            content: Column(
              children: _generalTemplates((source, measure) {
                Navigator.pop(context, (source: source, measure: measure));
              }),
            ),
            actions: const [],
          ),
        );
    if (!mounted || template == null || draft == null) return;
    final undo = await _edit(
      source: template.source,
      measure: template.measure,
    );
    if (mounted && undo != null) {
      await offerCreationUndo(context, 'Goal created', undo);
    }
  }

  List<Widget> _generalTemplates(
    void Function(WidgetSource, WidgetMeasure) choose,
  ) => [
    for (final general in _generalSources)
      for (final template in goalTemplates(WidgetSource.general(general)))
        GalleryEntryRow(
          (
            name: template.label,
            description: WidgetSource.general(general).unit(template.measure),
            icon: Icons.adjust,
            value: null,
            added: false,
            toggle: () async {
              choose(WidgetSource.general(general), template.measure);
              return null;
            },
            open: () async {
              choose(WidgetSource.general(general), template.measure);
              return null;
            },
          ),
          goalTemplate: true,
          run: (action) => action(),
        ),
  ];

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
    final used = goal.wasUsed(stats);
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
        if (used)
          const PopupMenuItem(value: 'archive', child: Text('Archive'))
        else
          const PopupMenuItem(value: 'delete', child: Text('Delete')),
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
            final keep = pins.any((pin) => pin.definitionId == goal.id)
                ? await choosePinnedCardFate(
                    context,
                    entity: 'goal',
                    action: 'Archive',
                  )
                : true;
            if (mounted && keep != null) {
              await _run(
                () => repository.archive(
                  goal,
                  stats,
                  widget.now,
                  keepToday: keep,
                ),
              );
            }
        }
      },
    );
  }

  Future<void> _delete(Goal goal) async {
    final pinned = pins.any((pin) => pin.definitionId == goal.id);
    final confirmed = await confirmEntityDeletion(
      context,
      entity: 'goal',
      permanent: goal.archived,
      consequences: pinned
          ? 'This goal is pinned to Today. Deleting it will also remove its pinned card.'
          : null,
    );
    if (!mounted || !confirmed) return;
    await _run(() async {
      if (!await repository.delete(
        goal.id,
        widget.now,
        archived: goal.archived,
      )) {
        throw StateError('The goal changed before deletion.');
      }
    });
  }

  void _cancelLayout() => setState(() {
    draft = null;
    additions.clear();
  });

  void _move(int from, int to) => setState(() {
    final next = [...current];
    next.insert(to, next.removeAt(from));
    draft = next;
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: loading,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton(
          onPressed: _refresh,
          child: const Text('Could not load goals. Retry'),
        );
      }
      final active = {
        for (final goal in [...goals, ...additions.map((edit) => edit.goal)])
          if (!goal.archived) goal.id: goal,
      };
      final archived = goals
          .where((goal) => goal.archived)
          .toList()
          .reversed
          .toList();
      final layout = current
          .where((item) => active.containsKey(item.id))
          .toList();
      final cards = [
        for (final (index, placement) in layout.indexed)
          if (active[placement.id] case final goal?)
            GoalCard(
              goal,
              stats,
              key: ValueKey(goal.id),
              actions: draft == null
                  ? _menu(goal)
                  : ListOrderActions(
                      title: goal.evaluate(stats).title,
                      index: index,
                      length: layout.length,
                      onMove: busy ? null : (to) => _move(index, to),
                    ),
            ),
      ];
      return PageControls(
        frame: widget.frame,
        leading: AddPageItem('Add goal', busy ? null : _gallery),
        customizeLabel: 'Customize Goals',
        customize: busy || draft != null
            ? null
            : () => setState(() => draft = [...placements]),
        cancel: busy || draft == null ? null : _cancelLayout,
        body: Column(
          spacing: OdinLayout.gap,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (draft != null)
              CustomizeActions(
                'Customize Goals',
                options: [
                  AddStandardPanel(
                    'Choose a standard goal template',
                    busy ? null : _standardGoals,
                  ),
                ],
                cancel: busy ? null : _cancelLayout,
                done: busy
                    ? null
                    : () => _run(() async {
                        await repository.savePlacements(
                          windows,
                          current,
                          additions: [...additions],
                        );
                        await repository.reconcile(stats, widget.now);
                        if (mounted) _cancelLayout();
                      }),
              ),
            if (cards.isEmpty)
              const Panel(
                'No goals on this page',
                Text('Use Add goal to set a target.'),
              )
            else if (draft == null)
              ...cards
            else
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorderItem: (from, to) {
                  if (!busy) _move(from, to);
                },
                children: [
                  for (final (index, card) in cards.indexed)
                    Padding(
                      key: card.key,
                      padding: EdgeInsets.only(
                        bottom: index + 1 == cards.length ? 0 : OdinLayout.gap,
                      ),
                      child: card,
                    ),
                ],
              ),
            ArchiveDisclosure(
              showArchived,
              toggle: () => setState(() => showArchived = !showArchived),
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: OdinLayout.gap,
                children: [
                  if (archived.isEmpty) const Text('No archived goals.'),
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
