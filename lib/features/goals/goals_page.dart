import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';
import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../insights/analytics_config.dart';
import '../insights/analytics_widget.dart';
import '../insights/statistics.dart';
import '../insights/widget_gallery.dart';
import '../today/dashboard_grid.dart';
import '../today/dashboard_layout.dart';
import '../../core/record_id.dart';
import 'goal.dart';
import 'goal_card.dart';
import 'goal_editor.dart';
import 'goal_repository.dart';

class GoalsPage extends StatefulWidget {
  const GoalsPage(this.repository, this.stats, this.now, {super.key});
  final GoalRepository repository;
  final Statistics stats;
  final DateTime now;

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
  bool busy = false;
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
    if (mounted) setState(() => loading = _load());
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
    ...layout,
    for (final goal in definitions)
      if (!goal.archived && !layout.any((item) => item.id == goal.id))
        WidgetPlacement(id: goal.id, width: PanelWidth.single),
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
        savedWidgets: () => [
          for (final goal in goals)
            if (!goal.archived)
              (
                name: goal.evaluate(stats).title,
                description: goal.evaluate(stats).sourceTitle,
                icon: Icons.adjust,
                value: null,
                added: current.any(
                  (item) => item.id == goal.id && !item.hidden,
                ),
                toggle: () => _toggleVisibility(goal.id),
                open: () => _edit(existing: goal),
              ),
        ],
        createWidget: _edit,
      ),
    );
  }

  GalleryTemplates _templates() {
    GalleryEntry option(WidgetSource source, GoalTemplate template) => (
      name: template.label,
      description: source.unit(template.measure),
      icon: Icons.adjust,
      value: null,
      added: false,
      toggle: () => _edit(source: source, measure: template.measure),
      open: () => _edit(source: source, measure: template.measure),
    );
    return (
      general: [
        for (final general in [
          GeneralSource.tasks,
          GeneralSource.taskRate,
          GeneralSource.perfect,
        ])
          for (final template in goalTemplates(WidgetSource.general(general)))
            option(WidgetSource.general(general), template),
      ],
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
              available: true,
              presets: () => [
                for (final template in goalTemplates(
                  WidgetSource.tracker(tracker),
                ))
                  option(WidgetSource.tracker(tracker), template),
              ],
            ),
      ],
      archived: [],
    );
  }

  Future<void> _toggleVisibility(String id) async {
    final next = [
      for (final item in current)
        item.id == id ? item.copyWith(hidden: !item.hidden) : item,
    ];
    if (draft != null) {
      setState(() => draft = next);
    } else {
      await _run(() => repository.savePlacements(windows, next));
    }
  }

  Widget _menu(Goal goal, WidgetPlacement placement, int index) {
    final status = goal.evaluate(stats).status;
    return PopupMenuButton<String>(
      tooltip: 'Manage goal',
      enabled: !busy,
      itemBuilder: (_) => [
        if (draft == null) ...[
          const PopupMenuItem(value: 'edit', child: Text('Goal settings')),
          if (status == GoalStatus.expired)
            const PopupMenuItem(value: 'extend', child: Text('Extend')),
          const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
          const PopupMenuItem(value: 'archive', child: Text('Archive')),
        ] else ...[
          for (final width in PanelWidth.values)
            CheckedPopupMenuItem(
              value: width.name,
              checked: placement.width == width,
              child: Text(width.label),
            ),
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
        PopupMenuItem(
          value: 'visibility',
          child: Text(placement.hidden ? 'Show on Goals' : 'Remove from Goals'),
        ),
      ],
      onSelected: (action) async {
        switch (action) {
          case 'edit':
            await _edit(existing: goal);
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
          case 'visibility':
            await _toggleVisibility(goal.id);
          case 'earlier' || 'later':
            final next = [...current];
            next.removeAt(index);
            next.insert(index + (action == 'earlier' ? -1 : 1), placement);
            setState(() => draft = next);
          default:
            final next = [...current];
            next[index] = placement.copyWith(
              width: PanelWidth.values.byName(action),
            );
            setState(() => draft = next);
        }
      },
    );
  }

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
        for (final goal in goals)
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
          if (active[placement.id] case final goal?
              when !placement.hidden || draft != null)
            (
              id: ValueKey(goal.id),
              width: placement.width,
              child: GoalCard(
                goal,
                stats,
                actions: _menu(goal, placement, index),
              ),
            ),
      ];
      return Column(
        spacing: OdinLayout.gap,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (draft == null)
                IconButton(
                  tooltip: 'Customize Goals',
                  icon: const Icon(Icons.tune),
                  onPressed: busy
                      ? null
                      : () => setState(() => draft = [...placements]),
                )
              else ...[
                TextButton(
                  onPressed: busy ? null : () => setState(() => draft = null),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          final layout = current;
                          await _run(() async {
                            await repository.savePlacements(windows, layout);
                            if (mounted) setState(() => draft = null);
                          });
                        },
                  child: const Text('Done'),
                ),
              ],
              OutlinedButton.icon(
                onPressed: busy ? null : _gallery,
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                icon: const Icon(Icons.add),
                label: const Text('Add goal'),
              ),
            ],
          ),
          if (cards.isEmpty)
            const Panel(
              'No goals on this page',
              Text('Use Add goal to set a target or show a saved goal.'),
            )
          else
            DashboardGrid(cards),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('Archive · ${archived.length}'),
            children: [
              if (archived.isEmpty) const Text('No archived goals'),
              if (archived.isNotEmpty)
                DashboardGrid([
                  for (final goal in archived)
                    (
                      id: ValueKey(goal.id),
                      width: PanelWidth.single,
                      child: GoalCard(goal, stats),
                    ),
                ]),
            ],
          ),
        ],
      );
    },
  );
}
