import '../../app/layout_reset_undo.dart';
import '../../app/undo.dart';
import '../../app/adaptive_card_layout.dart';
import '../../app/layout_card_actions.dart';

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
import 'dashboard_layout.dart';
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
  List<String> order = [];
  List<String>? draftOrder;
  late Future<List<String>> orderLoading = AnalyticsConfig(
    widget.workspace.tasks.db,
  ).todayOrder(OdinLayout.windows);
  final pinGrid = GlobalKey<PinnedStatisticsState>();
  final reset =
      LayoutDraft<
        ({List<DashboardTile> tiles, List<ChartPin> pins, List<String> order})
      >();
  bool saving = false;

  void _saveDraft() {
    final tiles = [...draft!];
    final ordered = draftOrder!;
    final byId = {for (final tile in tiles) 'panel:${tile.panel.name}': tile};
    _save(
      [for (final id in ordered) ?byId.remove(id), ...byId.values],
      standard:
          reset.canUndoReset &&
          tiles.length == 2 &&
          ordered.isEmpty &&
          draftPins!.isEmpty,
    );
  }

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
      final windows = OdinLayout.windows;
      final undo = reset.canUndoReset
          ? LayoutResetUndo(db, [
              DashboardLayout.key(windows),
              config.todayOrderKey(windows),
              'pins',
            ], guardSources: true)
          : null;
      var nextOrder = draftOrder ?? order;
      await db.transaction(() async {
        await undo?.start();
        await DashboardLayout.save(
          db,
          tiles,
          standard: standard,
          windows: windows,
        );
        if (pins != null && initial != null) {
          final removed = initial.difference(pins.map((pin) => pin.id).toSet());
          await config.removeTodayPins(
            OdinLayout.windows,
            (pin) => removed.contains(pin.id),
            retainDefinitions: true,
          );
          final current = await config.pins();
          final preferred = {for (final pin in pins) pin.id: pin};
          final split = {
            for (final pin in current)
              if (pin.platform == null &&
                  preferred[pin.id] != null &&
                  preferred[pin.id]!.width != pin.width)
                pin.id: '${pin.id}:${AnalyticsConfig.platformName(windows)}',
          };
          nextOrder = nextOrder.map((key) {
            if (!key.startsWith('pin:')) return key;
            final id = split[key.substring(4)];
            return id == null ? key : 'pin:$id';
          }).toList();
          await config.savePins([
            for (final pin in current)
              if (preferred[pin.id] case final placement?
                  when pin.onPlatform(windows))
                if (pin.platform == null && pin.width != placement.width) ...[
                  pin.copyWith(
                    platform: AnalyticsConfig.platformName(!windows),
                  ),
                  pin.copyWith(
                    id: split[pin.id],
                    platform: AnalyticsConfig.platformName(windows),
                    width: placement.width,
                  ),
                ] else
                  pin.copyWith(width: placement.width)
              else
                pin,
          ]);
        }
        await config.saveTodayOrder(windows, nextOrder);
        await undo?.finish();
      });
      if (pins != null) config.notifyPinsChanged();
      if (mounted) {
        setState(() {
          saved = (tiles: tiles, standard: standard, offerUpgrade: false);
          draft = null;
          draftPins = null;
          initialPinIds = null;
          order = nextOrder;
          draftOrder = null;
          reset.clear();
        });
        if (undo != null) {
          await offerCreationUndo(context, 'Layout reset', () async {
            if (!mounted || draft != null || saving || !await undo.restore()) {
              return false;
            }
            config.notifyPinsChanged();
            if (mounted) {
              setState(() {
                saved = null;
                loading = DashboardLayout.read(db, windows: windows);
                orderLoading = config.todayOrder(windows);
              });
            }
            return true;
          });
        }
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
    draftOrder = null;
    reset.clear();
  });

  @override
  Widget build(BuildContext context) {
    final TodayPage(:now, :facts, :workspace) = widget;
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
          editing: draft != null,
          done: draft == null || saving ? null : _saveDraft,
          customize:
              draft != null || saving || (current == null && result.hasError)
              ? null
              : _customize,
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
              : FutureBuilder(
                  future: orderLoading,
                  builder: (context, result) {
                    if (result.hasError) {
                      return TextButton(
                        onPressed: () => setState(
                          () =>
                              orderLoading = AnalyticsConfig(workspace.tasks.db)
                                  .todayOrder(OdinLayout.windows),
                        ),
                        child: const Text(
                          'Could not load dashboard order. Retry',
                        ),
                      );
                    }
                    if (result.data case final stored?
                        when saved == null && draft == null) {
                      order = stored;
                    }
                    return result.hasData &&
                            result.connectionState == ConnectionState.done
                        ? _dashboard(current, today, dailyEnabled)
                        : const Center(child: CircularProgressIndicator());
                  },
                ),
        );
      },
    );
  }

  Future<void> _customize() async {
    final pending = loading;
    try {
      final current = saved ?? await pending;
      if (!mounted || pending != loading || draft != null || saving) return;
      final state = pinGrid.currentState;
      if (state == null) return;
      final pins = await state.prepare();
      final savedOrder = await orderLoading;
      if (!mounted || draft != null || saving) return;
      if (saved == null) order = savedOrder;
      _begin(current, pins);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not load dashboard layout.')),
        );
      }
    }
  }

  void _begin(DashboardSelection current, List<ChartPin> pins) => setState(() {
    draft = [...current.tiles];
    draftPins = [...pins];
    initialPinIds = pins.map((pin) => pin.id).toSet();
    draftOrder = [...order];
  });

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
          if (dailyEnabled)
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
        ],
        if (shown.isEmpty && (draftPins?.isEmpty ?? false))
          const Text('No panels on your dashboard.'),
        PinnedStatistics(
          Statistics.cached(facts, now),
          AnalyticsConfig(workspace.tasks.db),
          now: now,
          editing: editing,
          key: pinGrid,
          draft: draftPins,
          order: draftOrder ?? order,
          enabled: !saving,
          onEnter: () => _begin(current, pinGrid.currentState!.readyPins!),
          onReorder: (ids) =>
              setState(() => draftOrder = ids.map(layoutId).toList()),
          onUnpin: (pin) => setState(() => draftPins!.remove(pin)),
          onResize: (id, width) => setState(() {
            final index = draftPins!.indexWhere((pin) => pin.id == id.value);
            draftPins![index] = draftPins![index].copyWith(width: width);
          }),
          cards: [
            for (final tile in shown)
              LayoutCard(
                id: (kind: CardKind.panel, value: tile.panel.name),
                title: tile.panel.label,
                family: switch (tile.panel) {
                  DashboardPanel.tasks ||
                  DashboardPanel.trackers => CardFamily.todayPair,
                  _ => CardFamily.solo,
                },
                width: PanelWidth.wide,
                actionWidth:
                    tile.panel == DashboardPanel.trackers &&
                        freezeEnabled(facts.history.preferences)
                    ? (OdinLayout.windows ? 152 : 108)
                    : 68,
                child: LayoutBuilder(
                  builder: (_, box) =>
                      _panel(tile.panel, today, panelWidth: box.maxWidth),
                ),
                action: layoutRemove(
                  'Remove from page',
                  () => setState(() => draft!.remove(tile)),
                ),
              ),
          ],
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
      options: [
        if (hidden.isNotEmpty)
          StandardPanelMenu<DashboardPanel>(
            enabled: !saving,
            tooltip: 'Restore a built-in Today panel',
            onSelected: (panel) => setState(() {
              draft!.insert(0, (panel: panel, width: PanelWidth.single));
              draftOrder!.remove('panel:${panel.name}');
              draftOrder!.insert(0, 'panel:${panel.name}');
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
                  reset.reset((
                    tiles: [...draft!],
                    pins: [...draftPins!],
                    order: [...draftOrder!],
                  ));
                  draft = DashboardLayout.defaults(windows: OdinLayout.windows);
                  draftPins = [];
                  draftOrder = [];
                }),
        ),
        if (reset.canUndoReset)
          CustomizeButton(
            'Undo reset',
            saving
                ? null
                : () => setState(() {
                    final snapshot = reset.undoReset()!;
                    draft = snapshot.tiles;
                    draftPins = snapshot.pins;
                    draftOrder = snapshot.order;
                  }),
          ),
      ],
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

  Widget _panel(DashboardPanel panel, DateTime today, {double? panelWidth}) {
    final TodayPage(:now, :facts, :workspace, :actions) = widget;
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
