import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';
import '../../app/layout.dart';
import '../../app/page_controls.dart';
import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../insights/analytics_config.dart';
import '../insights/analytics_widget.dart';
import '../insights/statistics.dart';
import '../insights/widget_gallery.dart';
import '../today/dashboard_layout.dart';
import '../../core/record_id.dart';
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
  }

  @override
  void dispose() {
    repository.changes.removeListener(_refresh);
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
    final (definitions, layout) = await (
      repository.read(),
      repository.placements(windows),
    ).wait;
    if (!mounted) return;
    setState(() {
      goals = definitions;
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

  Future<void> _edit({
    Goal? existing,
    WidgetSource? source,
    WidgetMeasure? measure,
  }) async {
    final config = AnalyticsConfig(repository.db);
    final (pins, statistics) = await (
      config.pins(),
      config.placements(windows),
    ).wait;
    if (!mounted) return;
    final id = existing?.id;
    final result = await editGoal(
      context,
      stats,
      existing: existing,
      source: source,
      measure: measure,
      todayPin:
          id != null &&
          pins.any(
            (pin) =>
                pin.definitionId == id &&
                (pin.platform == null ||
                    pin.platform == AnalyticsConfig.platformName(windows)),
          ),
      statisticsPin:
          id != null && statistics.any((item) => item.id == id && !item.hidden),
    );
    if (!mounted || result == null) return;
    if (draft != null) {
      setState(() => additions.add(result));
      return;
    }
    await _run(() async {
      await repository.save(
        result.goal,
        windows: windows,
        place: true,
        todayPin: result.today,
        statisticsPin: result.statistics,
      );
      await repository.reconcile(stats, widget.now);
    });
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
      await repository.save(goal.update({'end': dayKey(next)}));
      await repository.reconcile(stats, widget.now);
    });
  }

  Future<void> _gallery() async {
    await loading;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => WidgetGallery(
        goals: true,
        templates: _templates,
        createWidget: _edit,
      ),
    );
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

  List<Widget> _generalTemplates() => [
    for (final general in _generalSources)
      for (final template in goalTemplates(WidgetSource.general(general)))
        GalleryEntryRow(
          _template(WidgetSource.general(general), template),
          goalTemplate: true,
          run: busy
              ? null
              : (action) async {
                  try {
                    await action();
                  } catch (_) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Could not open goal settings.'),
                        ),
                      );
                    }
                  }
                },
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
  Widget _menu(Goal goal, WidgetPlacement placement, int index) {
    final status = goal.evaluate(stats).status;
    return PopupMenuButton<String>(
      tooltip: 'Manage goal',
      enabled: !busy,
      itemBuilder: (_) => [
        if (draft == null) ...[
          const PopupMenuItem(value: 'edit', child: Text('Goal settings')),
          const PopupMenuItem(value: 'expand', child: Text('Expand')),
          if (status == GoalStatus.expired)
            const PopupMenuItem(value: 'extend', child: Text('Extend')),
          const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
          const PopupMenuItem(value: 'archive', child: Text('Archive')),
        ] else ...[
          PopupMenuItem(
            value: 'earlier',
            enabled: index > 0,
            child: const Text('Move earlier'),
          ),
          PopupMenuItem(
            value: 'later',
            enabled: index + 1 < current.length,
            child: const Text('Move later'),
          ),
        ],
      ],
      onSelected: (action) async {
        switch (action) {
          case 'edit':
            await _edit(existing: goal);
          case 'expand':
            await showGoalDetails(context, goal, stats);
          case 'extend':
            await _extend(goal);
          case 'duplicate':
            await _run(() async {
              final copy = goal.update({
                'id': newRecordId(),
                'achievedAt': null,
              });
              await repository.save(copy, windows: windows, place: true);
              await repository.reconcile(stats, widget.now);
            });
          case 'archive':
            await _run(() => repository.archive(goal, stats, widget.now));
          case 'earlier' || 'later':
            final next = [...current];
            next.removeAt(index);
            next.insert(index + (action == 'earlier' ? -1 : 1), placement);
            setState(() => draft = next);
        }
      },
    );
  }

  void _cancelLayout() => setState(() {
    draft = null;
    additions.clear();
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
      final layout = current;
      final cards = [
        for (final (index, placement) in layout.indexed)
          if (active[placement.id] case final goal?)
            GoalCard(
              goal,
              stats,
              key: ValueKey(goal.id),
              actions: _menu(goal, placement, index),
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
            if (draft != null)
              Panel(
                'General',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _generalTemplates(),
                ),
                headerGap: 0,
              ),
            ArchiveSwitch(
              showArchived,
              toggle: busy || draft != null
                  ? null
                  : () => setState(() => showArchived = !showArchived),
            ),
            if (showArchived) ...[
              if (archived.isEmpty) const Text('No archived goals.'),
              for (final goal in archived)
                GoalCard(
                  goal,
                  stats,
                  key: ValueKey(goal.id),
                  actions: PopupMenuButton<String>(
                    tooltip: 'Archived goal options',
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'expand', child: Text('Expand')),
                    ],
                    onSelected: (_) => showGoalDetails(context, goal, stats),
                  ),
                ),
            ] else ...[
              if (cards.isEmpty)
                const Panel(
                  'No goals on this page',
                  Text('Use Add goal to set a target.'),
                ),
              ...cards,
            ],
          ],
        ),
      );
    },
  );
}
