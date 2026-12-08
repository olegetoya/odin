import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../reviews/daily_review.dart';
import '../reviews/review_facts.dart';
import '../reviews/review_schedule.dart';
import '../reviews/review_workspace.dart';
import '../reviews/weekly_review.dart';
import '../reviews/welcome.dart';
import '../tasks/task_panel.dart';
import '../trackers/day_menu.dart';
import 'dashboard.dart';
import 'dashboard_layout.dart';
import 'today_trackers.dart';

class TodayPage extends StatefulWidget {
  const TodayPage(
    this.now,
    this.facts,
    this.workspace,
    this.actions,
    this.openDay, {
    super.key,
  });
  final DateTime now;
  final ReviewFacts facts;
  final ReviewWorkspace workspace;
  final TaskActions actions;
  final ValueChanged<DateTime> openDay;

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> {
  late var loading = DashboardLayout.load(widget.workspace.tasks.db);
  List<DashboardTile>? saved;
  List<DashboardTile>? draft;
  bool saving = false;

  Future<void> _save() async {
    if (saving) return;
    final tiles = List<DashboardTile>.of(draft!);
    setState(() => saving = true);
    try {
      await DashboardLayout.save(widget.workspace.tasks.db, tiles);
      if (mounted) {
        setState(() {
          saved = tiles;
          draft = null;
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

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: loading,
    builder: (context, result) {
      final current = saved ?? result.data;
      if (current == null) {
        return result.hasError
            ? TextButton(
                onPressed: () => setState(
                  () =>
                      loading = DashboardLayout.load(widget.workspace.tasks.db),
                ),
                child: const Text('Could not load dashboard. Retry'),
              )
            : const Center(child: CircularProgressIndicator());
      }
      final TodayPage(:now, :facts, :workspace, :openDay) = widget;
      final today = localDay(now);
      final rest = facts.trackers.conditions(today).rest;
      final offer = ReviewSchedule(facts.history.preferences)
          .previousDraft(now, facts);
      final editing = draft != null;
      final shown = draft ?? current;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: OdinLayout.gap,
        children: [
          if (editing)
            _editorActions(shown)
          else ...[
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          MaterialLocalizations.of(context)
                              .formatFullDate(today),
                          style: const TextStyle(color: secondary),
                        ),
                      ),
                      DayMenu(
                        day: today,
                        today: today,
                        rest: rest,
                        repository: workspace.trackers,
                      ),
                      IconButton(
                        tooltip: 'Open daily review',
                        icon: const Icon(Icons.article_outlined),
                        onPressed: () =>
                            openDailyReview(context, workspace, today, now),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Customize dashboard',
                  icon: const Icon(Icons.tune),
                  onPressed: () => setState(() => draft = [...current]),
                ),
              ],
            ),
            if (rest != null)
              Text(rest.label, style: const TextStyle(color: secondary)),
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
          ],
          if (shown.isEmpty) const Text('No panels on your dashboard.'),
          _DashboardGrid(
            tiles: shown,
            buildPanel: (index, tile) {
              final panel = _panel(tile.panel, today);
              if (!editing) return panel;
              return DragTarget<DashboardPanel>(
                onWillAcceptWithDetails: (details) =>
                    !saving && details.data != tile.panel,
                onAcceptWithDetails: (details) {
                  final from = shown.indexWhere(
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
        ],
      );
    },
  );

  Widget _editorActions(List<DashboardTile> tiles) {
    final hidden = DashboardPanel.values.where(
      (panel) => !tiles.any((tile) => tile.panel == panel),
    );
    return Panel(
      'Customize dashboard',
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          if (hidden.isNotEmpty)
            PopupMenuButton<DashboardPanel>(
              enabled: !saving,
              tooltip: 'Add panel',
              onSelected: (panel) => setState(
                () => draft!.add((panel: panel, width: PanelWidth.single)),
              ),
              itemBuilder: (_) => [
                for (final panel in hidden)
                  PopupMenuItem(value: panel, child: Text(panel.label)),
              ],
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Text('Add panel'),
              ),
            ),
          TextButton(
            onPressed: saving
                ? null
                : () => setState(() => draft = DashboardLayout.defaults()),
            child: const Text('Reset to default'),
          ),
          TextButton(
            onPressed: saving ? null : () => setState(() => draft = null),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: saving ? null : _save,
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  void _move(int from, int to) => setState(() {
    final tiles = draft!;
    tiles.insert(to, tiles.removeAt(from));
  });

  Widget _tileActions(int index, DashboardTile tile, bool target) {
    final tiles = draft!;
    return Material(
      color: target
          ? Theme.of(context).colorScheme.primary.withValues(alpha: .18)
          : raised,
      borderRadius: BorderRadius.circular(8),
      child: Row(
        children: [
          if (!saving && tiles.length > 1)
            Draggable<DashboardPanel>(
              data: tile.panel,
              feedback: Material(
                color: raised,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(tile.panel.label),
                ),
              ),
              child: Tooltip(
                message: 'Drag ${tile.panel.label} to reorder',
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                  child: Icon(Icons.drag_indicator, color: secondary, size: 18),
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
            onPressed: saving || index == 0
                ? null
                : () => _move(index, index - 1),
            icon: const Icon(Icons.arrow_upward, size: 18),
          ),
          IconButton(
            tooltip: 'Move ${tile.panel.label} later',
            onPressed: saving || index == tiles.length - 1
                ? null
                : () => _move(index, index + 1),
            icon: const Icon(Icons.arrow_downward, size: 18),
          ),
          PopupMenuButton<String>(
            enabled: !saving,
            tooltip: 'Customize ${tile.panel.label}',
            onSelected: (value) => setState(() {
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

  Widget _panel(DashboardPanel panel, DateTime today) {
    final TodayPage(:now, :facts, :workspace, :actions, :openDay) = widget;
    return switch (panel) {
      DashboardPanel.tasks => TaskPanel(
        today,
        facts.tasks.on(today),
        actions,
        key: ValueKey((TaskPanel, today)),
        openCalendar: () => openDay(today),
      ),
      DashboardPanel.trackers => TodayTrackers(
        today,
        facts.trackers,
        workspace.trackers,
        key: ValueKey((TodayTrackers, today)),
      ),
      DashboardPanel.summary => Summary(facts.tasks, today),
      DashboardPanel.activity => ActivityBoard(facts.tasks, today, openDay),
      DashboardPanel.dailyReview => DailyReviewCard(
        today,
        now,
        facts,
        workspace,
      ),
      DashboardPanel.weeklyReview => _weekly(today),
    };
  }

  Widget _weekly(DateTime today) {
    final streak = widget.facts.consistency(today);
    return Panel(
      'Weekly planning & review',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Review streak ${streak.current} · Best ${streak.best}'),
          WeeklyReviewLinks(widget.now, widget.workspace),
        ],
      ),
    );
  }
}

class _DashboardGrid extends StatelessWidget {
  const _DashboardGrid({required this.tiles, required this.buildPanel});
  final List<DashboardTile> tiles;
  final Widget Function(int, DashboardTile) buildPanel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = OdinLayout.gap;
      final columns = box.maxWidth >= 1280
          ? 3
          : box.maxWidth >= 680
          ? 2
          : 1;
      final unit = (box.maxWidth - (columns - 1) * gap) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final (index, tile) in tiles.indexed)
            SizedBox(
              key: ValueKey(tile.panel),
              width: switch (tile.width) {
                PanelWidth.single => unit,
                PanelWidth.wide when columns == 3 => 2 * unit + gap,
                _ => box.maxWidth,
              },
              child: buildPanel(index, tile),
            ),
        ],
      );
    },
  );
}
