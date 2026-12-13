import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/page_controls.dart';
import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../insights/analytics_config.dart';
import '../insights/pin_editor.dart';
import '../insights/statistics.dart';
import '../reviews/daily_review.dart';
import '../reviews/review_facts.dart';
import '../reviews/review_repository.dart';
import '../trackers/tracker.dart';
import '../trackers/day_conditions.dart';
import '../reviews/review_schedule.dart';
import '../reviews/review_workspace.dart';
import '../reviews/weekly_review.dart';
import '../reviews/welcome.dart';
import '../tasks/task_panel.dart';
import 'dashboard.dart';
import 'dashboard_layout.dart';
import 'dashboard_grid.dart';
import 'today_trackers.dart';

class TodayPage extends StatefulWidget {
  const TodayPage(
    this.now,
    this.facts,
    this.workspace,
    this.actions,
    this.openDay, {
    this.frame,
    this.openTrackerDay,
    super.key,
  });
  final DateTime now;
  final ReviewFacts facts;
  final ReviewWorkspace workspace;
  final TaskActions actions;
  final ValueChanged<DateTime> openDay;
  final ValueChanged<DateTime>? openTrackerDay;

  final PageFrame? frame;

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> {
  late var loading = DashboardLayout.read(
    widget.workspace.tasks.db,
    windows: OdinLayout.windows,
  );
  DashboardSelection? saved;
  List<DashboardTile>? draft;
  List<ChartPin>? draftPins;
  Set<String>? initialPinIds;
  bool draftStandard = false;
  bool resetPins = false;
  bool saving = false;

  Future<void> _save(
    List<DashboardTile> tiles, {
    required bool standard,
  }) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      final db = widget.workspace.tasks.db;
      final pins = draftPins;
      final initial = initialPinIds;
      final config = AnalyticsConfig(db);
      await db.transaction(() async {
        await DashboardLayout.save(db, tiles, standard: standard);
        if (resetPins) {
          await config.removeTodayPins(OdinLayout.windows, (_) => true);
        } else if (pins != null && initial != null) {
          final removed = initial.difference(pins.map((pin) => pin.id).toSet());
          await config.removeTodayPins(
            OdinLayout.windows,
            (pin) => removed.contains(pin.id),
          );
          final current = await config.pins();
          final ids = current.map((pin) => pin.id).toSet();
          await config.savePins([
            for (final pin in pins)
              if (ids.contains(pin.id)) pin,
            for (final pin in current)
              if (!pins.any((item) => item.id == pin.id)) pin,
          ]);
        }
      });
      if (resetPins || pins != null) config.notifyPinsChanged();
      if (mounted) {
        setState(() {
          saved = (tiles: tiles, standard: standard, offerUpgrade: false);
          draft = null;
          draftPins = null;
          initialPinIds = null;
          resetPins = false;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save dashboard layout.')),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void _cancel() => setState(() {
    draft = null;
    draftPins = null;
    initialPinIds = null;
    resetPins = false;
  });

  @override
  Widget build(BuildContext context) {
    final TodayPage(:now, :facts, :workspace, :openDay) = widget;
    final today = localDay(now);
    final dailyEnabled = facts.history.enabled(ReviewKind.daily, now);
    return FutureBuilder(
      future: loading,
      builder: (context, result) {
        final current = saved ?? result.data;
        return PageControls(
          frame: widget.frame,
          leading: Text(
            MaterialLocalizations.of(context).formatFullDate(today),
            style: TextStyle(color: context.odin.secondary),
          ),
          customizeLabel: 'Customize dashboard',
          customize: current == null || draft != null || saving
              ? null
              : () => setState(() {
                  draft = [...current.tiles];
                  draftStandard = current.standard;
                }),
          cancel: draft == null || saving ? null : _cancel,
          body: current == null
              ? result.hasError
                    ? TextButton(
                        onPressed: () => setState(
                          () => loading = DashboardLayout.read(
                            workspace.tasks.db,
                            windows: OdinLayout.windows,
                          ),
                        ),
                        child: const Text('Could not load dashboard. Retry'),
                      )
                    : const Center(child: CircularProgressIndicator())
              : _dashboard(current, today, dailyEnabled),
        );
      },
    );
  }

  Widget _dashboard(
    DashboardSelection current,
    DateTime today,
    bool dailyEnabled,
  ) {
    final TodayPage(:now, :facts, :workspace, :openDay) = widget;
    final offer = ReviewSchedule(facts.history.preferences)
        .previousDraft(now, facts);
    final editing = draft != null;
    final tiles = draft ?? current.tiles;
    final shown = tiles.where((tile) => _available(tile.panel)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: OdinLayout.gap,
      children: [
        if (editing)
          _editorActions(tiles)
        else ...[
          if (dailyEnabled &&
              !shown.any((tile) => tile.panel == DashboardPanel.activity))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: IconButton(
                tooltip: 'Open daily review',
                icon: const Icon(Icons.article_outlined),
                onPressed: () =>
                    openDailyReview(context, workspace, today, now),
              ),
            ),
          if (freezeEnabled(facts.history.preferences) &&
              !shown.any((tile) => tile.panel == DashboardPanel.trackers))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: StreakFreezeButton(
                facts.trackers,
                workspace.trackers,
                day: today,
                compact: !OdinLayout.windows,
              ),
            ),
          if (dailyEnabled)
            WelcomeAnchor(
              now,
              facts,
              workspace,
              openDay,
              key: ValueKey((WelcomeAnchor, today)),
            ),
          if (offer != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.tonal(
                onPressed: () =>
                    openDailyReview(context, workspace, offer, now),
                child: const Text('Review yesterday'),
              ),
            ),
          if (current.offerUpgrade)
            Panel(
              'Dashboard layout',
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilledButton.tonal(
                    onPressed: saving
                        ? null
                        : () => _save(
                            DashboardLayout.defaults(
                              windows: OdinLayout.windows,
                            ),
                            standard: true,
                          ),
                    child: const Text('Use new default'),
                  ),
                  TextButton(
                    onPressed: saving
                        ? null
                        : () => _save(current.tiles, standard: false),
                    child: const Text('Keep current layout'),
                  ),
                ],
              ),
            ),
        ],
        if (shown.isEmpty) const Text('No panels on your dashboard.'),
        if (!editing && current.standard)
          if (OdinLayout.windows)
            _windowsDashboard(today)
          else
            Column(
              spacing: OdinLayout.gap,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final tile in shown)
                  KeyedSubtree(
                    key: ValueKey(tile.panel),
                    child: _panel(tile.panel, today),
                  ),
              ],
            )
        else
          _DashboardGrid(
            tiles: shown,
            buildPair: editing
                ? null
                : (first, second, firstWidth, secondWidth) {
                    if (!((first == DashboardPanel.tasks &&
                            second == DashboardPanel.trackers) ||
                        (first == DashboardPanel.trackers &&
                            second == DashboardPanel.tasks))) {
                      return null;
                    }
                    return _equalTaskPanels(
                      first,
                      second,
                      today,
                      firstWidth,
                      secondWidth,
                    );
                  },
            buildPanel: (_, tile) {
              final index = tiles.indexOf(tile);
              final panel = _panel(tile.panel, today);
              if (!editing) return panel;
              return DragTarget<DashboardPanel>(
                onWillAcceptWithDetails: (details) =>
                    !saving && details.data != tile.panel,
                onAcceptWithDetails: (details) {
                  final from = tiles.indexWhere(
                    (item) => item.panel == details.data,
                  );
                  if (from >= 0) _move(from, index);
                },
                builder: (context, candidates, rejected) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _tileActions(index, tile, candidates.isNotEmpty),
                    ExcludeFocus(child: IgnorePointer(child: panel)),
                  ],
                ),
              );
            },
          ),
        PinnedStatistics(
          Statistics.cached(facts, now),
          AnalyticsConfig(workspace.tasks.db),
          now: now,
          editing: editing,
          draft: resetPins ? const [] : draftPins,
          onRearrange: (pins, ids) => setState(() {
            draftPins = pins;
            initialPinIds ??= ids;
          }),
          openDay: openDay,
          openTrackerDay: widget.openTrackerDay,
        ),
      ],
    );
  }

  Widget _editorActions(List<DashboardTile> tiles) {
    final hidden = DashboardPanel.values.where(
      (panel) => _available(panel) && !tiles.any((tile) => tile.panel == panel),
    );
    return CustomizeActions(
      'Customize dashboard',
      cancel: saving ? null : _cancel,
      done: saving ? null : () => _save([...tiles], standard: draftStandard),
      options: [
        if (hidden.isNotEmpty)
          StandardPanelMenu<DashboardPanel>(
            enabled: !saving,
            tooltip: 'Restore a built-in Today panel',
            onSelected: (panel) => setState(() {
              draftStandard = false;
              draft!.add((panel: panel, width: PanelWidth.single));
            }),
            items: [
              for (final panel in hidden)
                PopupMenuItem(value: panel, child: Text(panel.label)),
            ],
          ),
        CustomizeButton(
          'Reset to default',
          saving
              ? null
              : () => setState(() {
                  draftStandard = true;
                  resetPins = true;
                  draft = DashboardLayout.defaults(windows: OdinLayout.windows);
                }),
        ),
      ],
    );
  }

  void _move(int from, int to) => setState(() {
    draftStandard = false;
    final tiles = draft!;
    tiles.insert(to, tiles.removeAt(from));
  });

  Widget _tileActions(int index, DashboardTile tile, bool target) {
    final tiles = draft!;
    final indices = [
      for (final (i, item) in tiles.indexed)
        if (_available(item.panel)) i,
    ];
    final before = indices.where((i) => i < index).lastOrNull;
    final after = indices.where((i) => i > index).firstOrNull;
    return Material(
      color: target
          ? Theme.of(context).colorScheme.primary.withValues(alpha: .18)
          : context.odin.raised,
      borderRadius: BorderRadius.circular(8),
      child: Row(
        children: [
          if (!saving && tiles.length > 1)
            Draggable<DashboardPanel>(
              data: tile.panel,
              feedback: Material(
                color: context.odin.raised,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(tile.panel.label),
                ),
              ),
              child: Tooltip(
                message: 'Drag ${tile.panel.label} to reorder',
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                  child: Icon(
                    Icons.drag_indicator,
                    color: context.odin.secondary,
                    size: 18,
                  ),
                ),
              ),
            )
          else
            const SizedBox(width: 8),
          Expanded(
            child: Text(
              tile.panel.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: 'Move ${tile.panel.label} earlier',
            onPressed: saving || before == null
                ? null
                : () => _move(index, before),
            icon: const Icon(Icons.arrow_upward, size: 18),
          ),
          IconButton(
            tooltip: 'Move ${tile.panel.label} later',
            onPressed: saving || after == null
                ? null
                : () => _move(index, after),
            icon: const Icon(Icons.arrow_downward, size: 18),
          ),
          PopupMenuButton<String>(
            enabled: !saving,
            tooltip: 'Customize ${tile.panel.label}',
            onSelected: (value) => setState(() {
              if (value == tile.width.name) return;
              draftStandard = false;
              if (value == 'hide') {
                tiles.removeAt(index);
              } else {
                tiles[index] = (
                  panel: tile.panel,
                  width: PanelWidth.values.byName(value),
                );
              }
            }),
            itemBuilder: (_) => [
              for (final width in PanelWidth.values)
                CheckedPopupMenuItem(
                  checked: tile.width == width,
                  value: width.name,
                  child: Text(width.label),
                ),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'hide', child: Text('Hide panel')),
            ],
          ),
        ],
      ),
    );
  }

  bool _available(DashboardPanel panel) => switch (panel) {
    DashboardPanel.dailyReview => widget.facts.history.enabled(
      ReviewKind.daily,
      widget.now,
    ),
    DashboardPanel.weeklyReport => widget.facts.history.enabled(
      ReviewKind.weekly,
      widget.now,
    ),
    _ => true,
  };

  Widget _windowsDashboard(DateTime today) => Column(
    spacing: OdinLayout.gap,
    children: [
      KeyedSubtree(
        key: const ValueKey(DashboardPanel.activity),
        child: _panel(DashboardPanel.activity, today),
      ),
      LayoutBuilder(
        builder: (_, box) {
          const first = DashboardPanel.tasks;
          const second = DashboardPanel.trackers;
          if (box.maxWidth < OdinLayout.pairBreakpoint) {
            return Column(
              spacing: OdinLayout.gap,
              children: [_panel(first, today), _panel(second, today)],
            );
          }
          final width = (box.maxWidth - OdinLayout.gap) / 2;
          return _equalTaskPanels(first, second, today, width, width);
        },
      ),
    ],
  );

  Widget _equalTaskPanels(
    DashboardPanel first,
    DashboardPanel second,
    DateTime today,
    double firstWidth,
    double secondWidth,
  ) => EqualHeightPanels(
    first: KeyedSubtree(
      key: ValueKey(first),
      child: _panel(first, today, panelWidth: firstWidth),
    ),
    second: KeyedSubtree(
      key: ValueKey(second),
      child: _panel(second, today, panelWidth: secondWidth),
    ),
    secondWidth: secondWidth,
  );

  Widget _panel(DashboardPanel panel, DateTime today, {double? panelWidth}) {
    final TodayPage(:now, :facts, :workspace, :actions, :openDay) = widget;
    return switch (panel) {
      DashboardPanel.tasks => TaskPanel(
        today,
        facts.tasks.on(today),
        preview: true,
        title: DashboardPanel.tasks.label,
        actions,
        plan: facts.tasks,
        key: ValueKey((TaskPanel, today)),
      ),
      DashboardPanel.trackers => TodayTrackers(
        today,
        facts.trackers,
        workspace.trackers,
        panelWidth: panelWidth,
        freezeAvailable: freezeEnabled(facts.history.preferences),
        key: ValueKey((TodayTrackers, today)),
      ),
      DashboardPanel.summary => Summary(
        Statistics.cached(facts, now),
        vertical: OdinLayout.windows,
      ),
      DashboardPanel.activity => ActivityBoard(
        facts.tasks,
        today,
        openDay,
        fitWeeks: OdinLayout.windows,
        titleAction:
            draft == null && facts.history.enabled(ReviewKind.daily, now)
            ? IconButton(
                tooltip: 'Open daily review',
                icon: const Icon(Icons.article_outlined),
                onPressed: () =>
                    openDailyReview(context, workspace, today, now),
              )
            : null,
      ),
      DashboardPanel.dailyReview => DailyReviewCard(
        today,
        now,
        facts,
        workspace,
        showStreak: true,
      ),
      DashboardPanel.weeklyReport => Panel(
        'Weekly reflection',
        WeeklyReviewLinks(now, workspace, planning: false, review: true),
      ),
    };
  }
}

class _DashboardGrid extends StatelessWidget {
  const _DashboardGrid({
    required this.tiles,
    required this.buildPanel,
    this.buildPair,
  });
  final List<DashboardTile> tiles;
  final Widget Function(int, DashboardTile) buildPanel;
  final Widget? Function(
    DashboardPanel first,
    DashboardPanel second,
    double firstWidth,
    double secondWidth,
  )?
  buildPair;

  @override
  Widget build(BuildContext context) => DashboardGrid(
    [
      for (final (index, tile) in tiles.indexed)
        (
          id: ValueKey(tile.panel),
          width: tile.width,
          child: buildPanel(index, tile),
        ),
    ],
    buildPair: buildPair == null
        ? null
        : (first, second, firstWidth, secondWidth) => buildPair!(
            (first as ValueKey<DashboardPanel>).value,
            (second as ValueKey<DashboardPanel>).value,
            firstWidth,
            secondWidth,
          ),
  );
}
