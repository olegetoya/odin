import 'dart:async';

import 'package:drift/drift.dart' show TableUpdate, TableUpdateQuery;

import '../../app/layout_reset_undo.dart';
import '../../app/adaptive_card_layout.dart';
import '../../app/layout_card_actions.dart';

import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/entity_dialogs.dart';
import '../../app/page_controls.dart';
import '../../app/obsidian.dart';
import '../../app/sticky_disclosure.dart';
import '../../app/undo.dart';
import '../../core/persistence/database.dart';
import '../goals/goal_repository.dart';
import '../goals/goals_page.dart';
import '../reviews/review_facts.dart';
import '../today/dashboard.dart';
import '../trackers/tracker.dart';
import 'analytics_config.dart';
import 'analytics_panels.dart';
import 'analytics_widget.dart';
import 'analytics_widget_card.dart';
import 'analytics_widget_editor.dart';
import 'charts.dart';
import 'statistics.dart';
import 'widget_gallery.dart';
import 'widget_presets.dart';
import 'widget_heatmap.dart';

class _StatisticsAddDialog extends StatelessWidget {
  const _StatisticsAddDialog();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.odin;
    Widget tile(bool goal, IconData icon, String title, String detail) =>
        OutlinedButton(
          onPressed: () => Navigator.pop(context, goal),
          style: OutlinedButton.styleFrom(
            foregroundColor: palette.text,
            backgroundColor: palette.raised,
            side: BorderSide(color: palette.border),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(6),
            ),
            minimumSize: const Size(0, 112),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              Icon(icon, size: 32, color: theme.colorScheme.primary),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.secondary,
                ),
              ),
            ],
          ),
        );

    return Dialog(
      insetPadding: odinEditorInsets,
      backgroundColor: palette.surface,
      shape: odinEditorShape.copyWith(side: BorderSide(color: palette.border)),
      child: SizedBox(
        width: 344,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Create', style: theme.textTheme.titleLarge),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close, size: 20, color: palette.secondary),
                  ),
                ],
              ),
              LayoutBuilder(
                builder: (context, box) {
                  final tiles = [
                    tile(true, Icons.adjust, 'Goal', 'Track a target'),
                    tile(
                      false,
                      Icons.bar_chart_outlined,
                      'Statistic',
                      'Analyze your data',
                    ),
                  ];
                  final minWidth =
                      MediaQuery.textScalerOf(context).scale(14) * 7;
                  return box.maxWidth < 2 * minWidth + 10
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 10,
                          children: tiles,
                        )
                      : IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 10,
                            children: [
                              for (final tile in tiles) Expanded(child: tile),
                            ],
                          ),
                        );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class InsightsPage extends StatefulWidget {
  const InsightsPage(
    this.facts,
    this.today,
    this.openDay,
    this.db, {
    this.frame,
    this.openTrackerDay,
    super.key,
  });
  final ReviewFacts facts;
  final DateTime today;
  final ValueChanged<DateTime> openDay;
  final ValueChanged<DateTime>? openTrackerDay;
  final OdinDatabase db;
  final PageFrame? frame;

  @override
  State<InsightsPage> createState() => _InsightsPageState();
}

class _InsightsPageState extends State<InsightsPage> {
  late final config = AnalyticsConfig(widget.db);
  late Future<({List<AnalyticsTile> tiles, bool legacy})> loading = config
      .overview(OdinLayout.windows);
  List<AnalyticsTile>? saved, draft;
  List<AnalyticsTile> hiddenPanels = [];
  List<AnalyticsTile>? draftHiddenPanels;
  List<WidgetPlacement>? draftPlacements;
  List<String> order = [];
  List<String>? draftOrder;
  List<WidgetPlacement> placements = [];
  List<AnalyticsWidgetDefinition> definitions = [];
  final goals = GlobalKey<GoalsSectionState>();
  late final goalRepository = GoalRepository(widget.db);
  bool galleryOpen = false;
  List<AnalyticsTile>? readyOverview;
  bool widgetsReady = false;
  final pendingDeletes = <String, Set<String>>{};
  final reset =
      LayoutDraft<
        ({
          List<AnalyticsTile> panels,
          List<AnalyticsTile> hidden,
          List<WidgetPlacement> placements,
          List<String> order,
          Map<String, Set<String>> deletes,
        })
      >();
  List<ChartPin> pins = [];
  late Future<void> widgetLoading = _loadWidgets();
  late final StreamSubscription<Set<TableUpdate>> _pinChanges;
  var _loadRevision = 0;

  @override
  void initState() {
    super.initState();
    _pinChanges = config.db
        .tableUpdates(
          const TableUpdateQuery.onTableName(AnalyticsConfig.pinMetadata),
        )
        .listen((_) => _refreshPins());
  }

  @override
  void dispose() {
    unawaited(_pinChanges.cancel());
    super.dispose();
  }

  void _refreshPins() {
    if (mounted) {
      setState(() {
        widgetLoading = _loadWidgets();
      });
    }
  }

  Future<void> _loadWidgets() async {
    final revision = ++_loadRevision;
    final windows = OdinLayout.windows;
    final (
      storedPlacements,
      storedHidden,
      storedDefinitions,
      storedPins,
      storedOrder,
    ) = await (
      config.placements(windows),
      config.hiddenPanels(windows),
      config.definitions(),
      config.pins(),
      config.overviewOrder(windows),
    ).wait;
    if (!mounted || revision != _loadRevision) return;
    setState(() {
      if (draftPlacements case final pending?) {
        // Keep placement changes that arrive while the draft is open.
        final changed = {
          for (final item in [...placements, ...storedPlacements])
            if (placements.any((old) => old.id == item.id && !old.hidden) !=
                storedPlacements.any(
                  (next) => next.id == item.id && !next.hidden,
                ))
              item.id,
        };
        final added = {
          for (final item in storedPlacements)
            if (!placements.any((old) => old.id == item.id))
              'widget:${item.id}': item.id,
        };
        final nextDraftOrder = _orderedIds([
          ...draft!,
          ...?draftHiddenPanels,
        ], pending);
        final orderedAdditions = [
          for (final key in storedOrder) ?added.remove(key),
          ...added.values,
        ];
        for (final id in orderedAdditions.reversed) {
          AnalyticsConfig.insertNewWidget(nextDraftOrder, id, draft!);
        }
        draftOrder = nextDraftOrder;
        draftPlacements = [
          for (final item in pending)
            if (!changed.contains(item.id)) item,
          for (final item in storedPlacements)
            if (changed.contains(item.id)) item,
        ];
      }
      placements = storedPlacements;
      hiddenPanels = storedHidden;
      definitions = storedDefinitions;
      pins = storedPins;
      order = storedOrder;
    });
  }

  StatsPeriod period = StatsPeriod.last30;
  DateTime? selectedAnchor;
  DateTime get anchor => selectedAnchor ?? stats.today;
  bool allHabits = false;
  bool saving = false;

  Statistics get stats => Statistics.cached(widget.facts, widget.today);
  List<Tracker> get trackers => widget.facts.trackers.trackers;
  DateSpan get span => period.span(anchor, stats.first, stats.today);
  @override
  Widget build(BuildContext context) {
    final range = span;
    return PageControls(
      frame: widget.frame,
      leading: _addMenu(),
      customizeLabel: 'Customize Statistics',
      editing: draft != null,
      done: draft == null || saving ? null : _saveLayout,
      customize: saving || draft != null ? null : _customize,
      cancel: draft == null || saving ? null : _cancelLayout,
      body: Column(
        spacing: OdinLayout.gap,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (draftPlacements != null) _customizeActions(stats.totals(range)),
          GoalsSection(
            goalRepository,
            stats,
            widget.today,
            key: goals,
            canCustomize: () =>
                widgetsReady &&
                readyOverview != null &&
                !saving &&
                !galleryOpen,
            onCustomize: () {
              if (readyOverview case final panels? when widgetsReady) {
                _begin(panels);
              }
            },
          ),
          Text('Statistics', style: Theme.of(context).textTheme.titleLarge),
          _periodControl(range),
          _overview(stats.totals(range)),
        ],
      ),
    );
  }

  Future<void> _openCreationGallery() async {
    if (saving || galleryOpen || draft != null) return;
    setState(() => galleryOpen = true);
    try {
      final goal = await showDialog<bool>(
        context: context,
        builder: (_) => const _StatisticsAddDialog(),
      );
      if (!mounted || goal == null || saving || draft != null) return;
      if (goal) {
        await goals.currentState?.openGallery();
      } else {
        await _addWidget();
      }
    } finally {
      if (mounted) setState(() => galleryOpen = false);
    }
  }

  Widget _addMenu() => OutlinedButton(
    onPressed: saving || galleryOpen || draft != null
        ? null
        : _openCreationGallery,
    style: OutlinedButton.styleFrom(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    child: const Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [Icon(Icons.add, size: 18), Text('Add')],
    ),
  );

  void _cancelLayout() => setState(() {
    goals.currentState?.cancelLayout();
    draft = null;
    draftHiddenPanels = null;
    draftPlacements = null;
    draftOrder = null;
    pendingDeletes.clear();
    reset.clear();
  });

  Future<void> _customize() async {
    while (mounted && !saving && !galleryOpen && draft == null) {
      final overviewLoad = loading;
      final cardsLoad = widgetLoading;
      try {
        final overview = await overviewLoad;
        await cardsLoad;
        await goals.currentState?.prepareCustomize();
        if (!mounted) return;
        if (overviewLoad != loading || cardsLoad != widgetLoading) continue;
        _begin(saved ?? overview.tiles);
        return;
      } catch (_) {
        if (overviewLoad != loading || cardsLoad != widgetLoading) continue;
        _error('Could not load layout.');
        return;
      }
    }
  }

  void _begin(List<AnalyticsTile> panels) {
    if (saving || galleryOpen || draft != null) return;
    setState(() {
      final section = goals.currentState;
      if (section != null && !section.ready) return;
      section?.customize();
      draft = [...panels];
      draftPlacements = [...placements];
      draftHiddenPanels = [...hiddenPanels];
      draftOrder = _orderedIds([...panels, ...hiddenPanels], placements);
    });
  }

  Widget _periodControl(DateSpan range) {
    final navigable = period != StatsPeriod.all;
    final previous = period.shift(anchor, -1);
    final next = period.shift(anchor, 1);
    final label = selectedAnchor == null
        ? switch (period) {
            StatsPeriod.week => 'This week',
            StatsPeriod.month => 'This month',
            StatsPeriod.year => 'This year',
            _ => period.label,
          }
        : period.label;
    return DecoratedBox(
      key: const ValueKey('Statistics period'),
      decoration: BoxDecoration(
        color: context.odin.surface,
        border: Border.all(color: context.odin.border),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Previous period',
            icon: const Icon(Icons.chevron_left),
            onPressed:
                navigable &&
                    period
                            .span(previous, stats.first, stats.today)
                            .start
                            .year >=
                        1
                ? () => setState(() => selectedAnchor = previous)
                : null,
          ),
          Expanded(
            child: PopupMenuButton<StatsPeriod>(
              tooltip: 'Choose period',
              onSelected: _period,
              itemBuilder: (_) => [
                if (selectedAnchor != null)
                  PopupMenuItem(
                    value: period,
                    child: const Text('Current period'),
                  ),
                for (final item in StatsPeriod.standard)
                  CheckedPopupMenuItem(
                    value: item,
                    checked: period == item,
                    child: Text(item.label),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Column(
                  children: [
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      spanLabel(context, range),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.odin.secondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Next period',
            icon: const Icon(Icons.chevron_right),
            onPressed:
                navigable &&
                    selectedAnchor != null &&
                    period
                            .span(next, stats.first, stats.today)
                            .start
                            .compareTo(
                              period
                                  .span(stats.today, stats.first, stats.today)
                                  .start,
                            ) <=
                        0
                ? () => setState(
                    () => selectedAnchor =
                        period.shift(next, 0) == period.shift(stats.today, 0)
                        ? null
                        : next,
                  )
                : null,
          ),
        ],
      ),
    );
  }

  void _period(StatsPeriod next) => setState(() {
    period = next;
    selectedAnchor = null;
  });

  Widget _overview(PeriodStatistics data) => FutureBuilder(
    future: loading,
    builder: (context, result) {
      final current = saved ?? result.data?.tiles;
      if (current == null) {
        return result.hasError
            ? TextButton(
                onPressed: () => setState(
                  () => loading = config.overview(OdinLayout.windows),
                ),
                child: const Text('Could not load layout. Retry'),
              )
            : const Center(child: CircularProgressIndicator());
      }
      readyOverview = current;
      return _overviewGrid(draft ?? current, data);
    },
  );

  Widget _customizeActions(PeriodStatistics data) {
    final absent = AnalyticsConfig.generalPanels
        .where(
          (panel) =>
              (panel != AnalyticsPanel.reports || _hasReports(data)) &&
              !draft!.any((tile) => tile.panel == panel),
        )
        .toList();
    return CustomizeActions(
      options: [
        if (absent.isNotEmpty)
          StandardPanelMenu<AnalyticsPanel>(
            enabled: !saving,
            tooltip: 'Restore a built-in Statistics panel',
            onSelected: (panel) => _togglePanel(draft!, panel),
            items: [
              for (final panel in absent)
                PopupMenuItem(value: panel, child: Text(panel.label)),
            ],
          ),
        CustomizeButton(
          'Reset to default',
          saving
              ? null
              : () => setState(() {
                  reset.reset((
                    panels: [...draft!],
                    hidden: [...draftHiddenPanels!],
                    placements: [...draftPlacements!],
                    order: [...draftOrder!],
                    deletes: {...pendingDeletes},
                  ));
                  draft = AnalyticsConfig.overviewDefaults(
                    windows: OdinLayout.windows,
                  );
                  draftPlacements = [];
                  draftHiddenPanels = [];
                  draftOrder = [];
                  pendingDeletes.clear();
                  goals.currentState?.resetLayout();
                }),
        ),
        if (reset.canUndoReset)
          CustomizeButton(
            'Undo reset',
            saving
                ? null
                : () => setState(() {
                    final snapshot = reset.undoReset()!;
                    draft = snapshot.panels;
                    draftHiddenPanels = snapshot.hidden;
                    draftPlacements = snapshot.placements;
                    draftOrder = snapshot.order;
                    pendingDeletes
                      ..clear()
                      ..addAll(snapshot.deletes);
                    goals.currentState?.undoReset();
                  }),
          ),
      ],
    );
  }

  Future<void> _addWidget() async {
    try {
      await widgetLoading;
      if (!mounted) return;
      await showWidgetGallery(
        context,
        widget.db,
        templates: _templateEntries,
        create: _createWidget,
        refresh: _refreshGallery,
      );
    } catch (_) {
      _error('Could not open statistic gallery.');
    }
  }

  Future<void> _refreshGallery() async {
    config.notifyPinsChanged();
    if (!mounted) return;
    try {
      await widgetLoading;
    } catch (_) {
      // The page exposes its existing retry for a failed reload.
    }
  }

  WidgetPlacement? _placementFor(List<WidgetPlacement> items, String id) =>
      items.where((item) => item.id == id).firstOrNull;

  Future<CreationUndo?> _addPreset(AnalyticsWidgetDefinition template) {
    final windows = OdinLayout.windows;
    return config.db.transaction(() async {
      final existing = (await config.definitions())
          .where((definition) => definition.presetKey == template.presetKey)
          .firstOrNull;
      if (existing == null) {
        return _storeCreation((
          definition: template,
          pin: null,
          placement: null,
        ));
      }

      final current = await config.placements(windows);
      final previous = _placementFor(current, existing.id);
      if (previous != null && !previous.hidden) return null;
      if (previous == null) {
        await config.saveWidget(existing, placeOnWindows: windows);
      } else {
        await config.savePlacements(windows, [
          for (final item in current)
            if (item.id == existing.id) item.copyWith(hidden: false) else item,
        ]);
      }
      final added = _placementFor(
        await config.placements(windows),
        existing.id,
      )!;
      return () => config.db.transaction(() async {
        final placements = await config.placements(windows);
        final actual = _placementFor(placements, existing.id);
        final definition = (await config.definitions())
            .where((item) => item.id == existing.id)
            .firstOrNull;
        if (jsonEncode(actual?.toJson()) != jsonEncode(added.toJson()) ||
            jsonEncode(definition?.toJson()) != jsonEncode(existing.toJson())) {
          return false;
        }
        await config.savePlacements(windows, [
          for (final item in placements)
            if (item.id != existing.id) item else ?previous,
        ]);
        if (previous == null) {
          await config.saveOverviewOrder(windows, [
            for (final key in await config.overviewOrder(windows))
              if (key != _widgetId(existing.id)) key,
          ]);
        }
        return true;
      });
    });
  }

  Future<void> _removeWidget(String id) async {
    final linked = (await config.pins())
        .where((pin) => pin.definitionId == id)
        .map((pin) => pin.id)
        .toSet();
    if (!mounted) return;
    final session = draft;
    final confirmed = await confirmEntityDeletion(
      context,
      entity: 'widget',
      permanent: true,
      consequences: linked.isEmpty
          ? null
          : 'Linked cards will be unpinned from Today.',
    );
    if (!mounted || !confirmed || session != draft) return;
    if (draftPlacements case final pending?) {
      setState(() {
        pendingDeletes[id] = linked;
        draftPlacements = pending.where((item) => item.id != id).toList();
      });
      return;
    }
    await _withRemovalUndo(() async {
      final removal = await config.db.transaction(() async {
        await _checkLinkedPins({id: linked});
        return config.removeWidgets(OdinLayout.windows, {
          id,
        }, removeToday: true);
      });
      if (mounted) await (widgetLoading = _loadWidgets());
      return removal;
    });
  }

  Future<void> _checkLinkedPins(Map<String, Set<String>> expected) async {
    if (expected.isEmpty) return;
    final current = await config.pins();
    for (final entry in expected.entries) {
      final linked = current
          .where((pin) => pin.definitionId == entry.key)
          .map((pin) => pin.id)
          .toSet();
      if (!linked.containsAll(entry.value) ||
          !entry.value.containsAll(linked)) {
        throw StateError('The linked cards changed before deletion.');
      }
    }
  }

  Future<void> _withRemovalUndo(
    Future<WidgetRemoval?> Function() change,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    WidgetRemoval? removal;
    await saveChange(
      messenger,
      () async {
        removal = await change();
        return removal == null ? null : 'statistics-widget-removal';
      },
      undo: (
        message: 'Widget removed',
        restore: (_) async {
          final restored = await config.undoWidgetRemoval(removal!);
          if (mounted) await (widgetLoading = _loadWidgets());
          return restored;
        },
      ),
    );
  }

  GalleryTemplates _templateEntries() {
    GallerySource trackerSource(Tracker tracker) => (
      id: tracker.id,
      name: tracker.title,
      description: tracker.archived == null
          ? tracker.kind.label
          : '${tracker.kind.label} · Archived',
      icon: tracker.icon,
      archived: tracker.archived != null,
      presets: () => _sourceTemplates(WidgetSource.tracker(tracker)),
    );
    return (
      active: [
        for (final tracker in trackers)
          if (tracker.archived == null) trackerSource(tracker),
      ],
      archived: [
        for (final tracker in trackers)
          if (tracker.archived != null) trackerSource(tracker),
      ],
    );
  }

  bool _isCanonicalPreset(AnalyticsWidgetDefinition definition) =>
      isCanonicalWidgetPreset(
        definition,
        resolveWidgetSource(stats, definition.sourceId),
      );

  List<GalleryEntry> _sourceTemplates(WidgetSource source) => [
    for (final preset in trackerPresets(source))
      _preset(
        source,
        preset.view,
        preset.measure,
        preset.label,
        preset.description,
      ),
  ];

  GalleryEntry _preset(
    WidgetSource source,
    WidgetView view,
    WidgetMeasure measure,
    String label,
    String description,
  ) {
    final key = '${source.id}:${view.name}:${measure.name}';
    final restored = definitions
        .where((item) => item.presetKey == key)
        .firstOrNull;
    return (
      name: label,
      description: description,
      icon: _galleryIcon(view),
      value: view == WidgetView.metric
          ? () => formatWidgetValue(
              context,
              source,
              source.unit(measure),
              source.value(stats, span, measure),
            )
          : null,
      added:
          restored != null &&
          placements.any((item) => item.id == restored.id && !item.hidden),
      presetKey: key,
      toggle: () => _addPreset(
        AnalyticsWidgetDefinition(
          sourceId: source.id,
          view: view,
          measure: measure,
          title: '${source.title} ? $label',
          presetKey: key,
          showLimit:
              view == WidgetView.line && source.tracker?.kind.threshold == true,
        ),
      ),
      open: null,
    );
  }

  IconData _galleryIcon(WidgetView view) => switch (view) {
    WidgetView.metric => Icons.pin_outlined,
    WidgetView.bar || WidgetView.distribution => Icons.bar_chart,
    WidgetView.board => Icons.grid_on,
    WidgetView.comparison => Icons.table_chart_outlined,
    WidgetView.goal => Icons.adjust,
    _ => Icons.show_chart,
  };

  Future<void> _togglePanel(
    List<AnalyticsTile> layout,
    AnalyticsPanel panel,
  ) async {
    final hidden = draftHiddenPanels ?? hiddenPanels;
    final visible = layout.where((tile) => tile.panel == panel).firstOrNull;
    final nextHidden = [
      for (final tile in hidden)
        if (tile.panel != panel) tile,
      ?visible,
    ];
    final next = [
      if (visible == null)
        (
          panel: panel,
          width: AnalyticsConfig.standardWidth(panel, OdinLayout.windows),
        ),
      for (final tile in layout)
        if (tile.panel != panel) tile,
    ];
    final key = _panelId(panel);
    final nextOrder = _orderedIds(next, draftPlacements ?? placements)
      ..remove(key);
    if (visible == null) nextOrder.insert(0, key);
    if (draft != null) {
      setState(() {
        draft = next;
        draftHiddenPanels = nextHidden;
        draftOrder = nextOrder;
      });
      return;
    }
    final windows = OdinLayout.windows;
    await config.db.transaction(() async {
      await config.saveOverview(windows, next);
      await config.saveHiddenPanels(windows, nextHidden);
      await config.saveOverviewOrder(windows, nextOrder);
    });
    if (mounted) {
      setState(() {
        saved = next;
        hiddenPanels = nextHidden;
        order = nextOrder;
      });
    }
  }

  String _definitionTitle(AnalyticsWidgetDefinition definition) =>
      definition.displayTitle(resolveWidgetSource(stats, definition.sourceId));

  Future<CreationUndo?> _createWidget() async {
    CreationUndo? undo;
    final edit = await editAnalyticsWidget(
      context,
      stats,
      span,
      period,
      persist: (edit) async => undo = await _storeCreation(edit),
    );
    return edit == null ? null : undo;
  }

  Future<CreationUndo> _storeCreation(WidgetEdit edit) async {
    final definition = edit.definition;
    final id = definition.id;
    final windows = OdinLayout.windows;
    Future<String> footprint() async => jsonEncode([
      for (final platform in [windows, !windows])
        _placementFor(await config.placements(platform), id)?.toJson(),
      [
        for (final pin in await config.pins())
          if (pin.definitionId == id) pin.toJson(),
      ],
    ]);

    final created = await config.db.transaction(() async {
      await config.saveWidget(
        definition,
        placeOnWindows: windows,
        pin: edit.pin,
      );
      return footprint();
    });
    return () => config.db.transaction(() async {
      final saved = (await config.definitions())
          .where((item) => item.id == id)
          .firstOrNull;
      if (jsonEncode(saved?.toJson()) != jsonEncode(definition.toJson()) ||
          await footprint() != created) {
        return false;
      }
      await config.deleteWidgets({id});
      return true;
    });
  }

  Future<void> _editWidget({
    required AnalyticsWidgetDefinition existing,
    required WidgetPlacement placement,
  }) async {
    if (saving) return;
    final existingPin = await config.pinFor(existing.id, OdinLayout.windows);
    if (!mounted) return;
    final edit = await editAnalyticsWidget(
      context,
      stats,
      span,
      period,
      existing: existing,
      placement: placement,
      todayPin: existingPin,
      fixedPresetCalculation: _isCanonicalPreset(existing),
    );
    if (!mounted || edit == null) return;
    final definition = edit.definition;
    final pin = edit.pin;
    await _writeWidgets(
      () => config.saveWidget(
        definition,
        pin: pin,
        unpinOnWindows: existingPin != null && pin == null
            ? OdinLayout.windows
            : null,
        updatePlacement: edit.placement,
        placementOnWindows: OdinLayout.windows,
      ),
    );
  }

  Future<void> _writeWidgets(Future<void> Function() write) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await write();
      if (mounted) await (widgetLoading = _loadWidgets());
    } catch (_) {
      _error('Could not save widget changes.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void _error(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  String _panelId(AnalyticsPanel panel) => 'panel:${panel.name}';
  String _widgetId(String id) => 'widget:$id';

  List<String> _orderedIds(
    List<AnalyticsTile> tiles,
    List<WidgetPlacement> current,
  ) => AnalyticsConfig.orderedIds(tiles, current, draftOrder ?? order);

  Widget _overviewGrid(List<AnalyticsTile> tiles, PeriodStatistics data) =>
      FutureBuilder(
        future: widgetLoading,
        builder: (context, result) {
          widgetsReady =
              !result.hasError &&
              result.connectionState == ConnectionState.done;
          if (result.hasError) {
            return TextButton(
              onPressed: () => setState(() => widgetLoading = _loadWidgets()),
              child: const Text('Could not load saved widgets. Retry'),
            );
          }
          final current = draftPlacements ?? placements;
          final visible = tiles
              .where(
                (tile) =>
                    tile.panel != AnalyticsPanel.reports || _hasReports(data),
              )
              .toList();
          final cards = <String, LayoutCard>{
            for (final tile in visible)
              _panelId(tile.panel): LayoutCard(
                id: (kind: CardKind.panel, value: tile.panel.name),
                title: tile.panel.label,
                width: tile.width,
                family: switch (tile.panel) {
                  AnalyticsPanel.completion ||
                  AnalyticsPanel.adherence ||
                  AnalyticsPanel.reports => CardFamily.metric,
                  AnalyticsPanel.completedTrend ||
                  AnalyticsPanel.board => CardFamily.chart,
                  _ => CardFamily.solo,
                },
                child: _panel(tile.panel, data),
                action: layoutRemove(
                  'Remove from page',
                  () => _togglePanel(draft!, tile.panel),
                ),
              ),
            for (final placement in current)
              if (!placement.hidden)
                _widgetId(placement.id): _overviewCard(placement),
          };
          return AdaptiveCardLayout(
            [for (final id in _orderedIds(visible, current)) ?cards[id]],
            editing: draft != null,
            enabled: !saving && !galleryOpen,
            enter: widgetsReady ? () => _begin(tiles) : null,
            canEnter: () => goals.currentState?.ready ?? true,
            reorder: (ids) => setState(() {
              final ordered = ids
                  .map(
                    (id) => id.kind == CardKind.panel
                        ? 'panel:${id.value}'
                        : _widgetId(id.value),
                  )
                  .toList();
              draftOrder = [
                ...ordered,
                for (final id in _orderedIds([
                  ...draft!,
                  ...draftHiddenPanels!,
                ], current))
                  if (!ordered.contains(id)) id,
              ];
            }),
            resize: (id, width) => setState(() {
              if (id.kind == CardKind.panel) {
                final index = draft!.indexWhere(
                  (tile) => tile.panel.name == id.value,
                );
                draft![index] = (panel: draft![index].panel, width: width);
              } else {
                final index = draftPlacements!.indexWhere(
                  (item) => item.id == id.value,
                );
                draftPlacements![index] = draftPlacements![index].copyWith(
                  width: width,
                );
              }
            }),
          );
        },
      );

  LayoutCard _overviewCard(WidgetPlacement placement) {
    final definition = definitions
        .where((item) => item.id == placement.id)
        .firstOrNull;
    final title = definition == null
        ? 'Widget unavailable'
        : _definitionTitle(definition);
    return LayoutCard(
      id: (kind: CardKind.statistic, value: placement.id),
      title: title,
      width: placement.width,
      family: definition?.view.layoutFamily ?? CardFamily.solo,
      minimumWidth: definition?.measure.streak == true ? 245 : 0,
      child: definition == null
          ? const Panel(
              'Widget unavailable',
              Text('Use Customize to remove this placement.'),
            )
          : AnalyticsWidgetCard(
              definition,
              stats,
              placement.resolve(definition, stats, span),
              placement.effectivePeriod(definition, period),
              placementPeriod: placement.period,
              placementRange: placement.range,
              followsPage: placement.followPage,
              actions: _savedMenu(definition, placement),
              openDay: widget.openDay,
              openTrackerDay: widget.openTrackerDay,
            ),
      action: layoutRemove(
        'Delete widget',
        () => _removeWidget(placement.id),
        icon: Icons.delete_outline,
      ),
    );
  }

  Widget _savedMenu(
    AnalyticsWidgetDefinition definition,
    WidgetPlacement placement,
  ) {
    final pin = pins
        .where(
          (pin) =>
              pin.definitionId == definition.id &&
              pin.onPlatform(OdinLayout.windows),
        )
        .firstOrNull;
    final effective = placement.effectivePeriod(definition, period);
    return PopupMenuButton<String>(
      tooltip: '${_definitionTitle(definition)} options',
      enabled: !saving,
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'edit', child: Text('Edit widget')),
        PopupMenuItem(
          value: 'pin',
          child: Text(pin == null ? 'Pin to Today' : 'Unpin from Today'),
        ),
        PopupMenuItem(
          value: 'remove',
          child: Text(
            'Delete widget',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
      onSelected: (action) async {
        switch (action) {
          case 'edit':
            await _editWidget(existing: definition, placement: placement);
          case 'pin':
            await _writeWidgets(
              () => config.setTodayPin(
                definition,
                OdinLayout.windows,
                pinned: pin == null,
                placement: pin != null
                    ? null
                    : _pinPlacement(
                        definition,
                        effective,
                        placement.resolve(definition, stats, span),
                      ),
              ),
            );
          case 'remove':
            await _removeWidget(placement.id);
        }
      },
    );
  }

  ChartPin _pinPlacement(
    AnalyticsWidgetDefinition definition,
    StatsPeriod effective,
    DateSpan resolved,
  ) {
    final pin = ChartPin.forWidget(definition, OdinLayout.windows);
    return selectedAnchor != null || effective == StatsPeriod.custom
        ? pin.copyWith(period: StatsPeriod.custom, range: resolved)
        : pin.copyWith(period: effective);
  }

  Future<void> _pinStandard(AnalyticsPanel panel, String sourceId) async {
    final source = resolveWidgetSource(stats, sourceId);
    final view = panel == AnalyticsPanel.board
        ? WidgetView.board
        : WidgetView.bar;
    if (source == null) return;
    final definition = AnalyticsWidgetDefinition(
      id: 'standard:${panel.name}',
      sourceId: sourceId,
      view: view,
      measure: source.measures(view).first,
      title: panel == AnalyticsPanel.board
          ? taskCompletionBoardTitle
          : 'Completed tasks',
    );
    await _writeWidgets(
      () => config.db.transaction(() async {
        if (await config.pinFor(definition.id, OdinLayout.windows) == null) {
          await config.saveWidget(
            definition,
            pin: _pinPlacement(definition, period, span),
          );
        }
      }),
    );
  }

  Future<void> _saveLayout() async {
    if (saving || draft == null) return;
    final layout = [...draft!];
    final nextPlacements = [...draftPlacements!];
    final removed = {...pendingDeletes};
    final windows = OdinLayout.windows;
    final undo =
        reset.canUndoReset &&
            removed.isEmpty &&
            !(goals.currentState?.hasPendingActions ?? false)
        ? LayoutResetUndo(config.db, [
            config.overviewKey(windows),
            config.overviewOrderKey(windows),
            config.hiddenPanelKey(windows),
            config.placementsKey(windows),
            'goals.placements.${AnalyticsConfig.platformName(windows)}',
          ], guardSources: true)
        : null;
    final nextHidden = [...draftHiddenPanels!];
    final nextOrder = _orderedIds([...layout, ...nextHidden], nextPlacements);
    setState(() => saving = true);
    try {
      await _withRemovalUndo(() async {
        final removal = await config.db.transaction(() async {
          await undo?.start();
          await config.saveOverview(OdinLayout.windows, layout);
          await config.saveHiddenPanels(windows, nextHidden);
          await _checkLinkedPins(removed);
          final removal = await config.removeWidgets(
            OdinLayout.windows,
            removed.keys.toSet(),
            removeToday: true,
            deleteSource: true,
          );
          await config.savePlacements(windows, nextPlacements);
          await config.saveOverviewOrder(windows, nextOrder);
          await goals.currentState?.saveLayout();
          await undo?.finish();
          return removal;
        });
        if (mounted) {
          setState(() => saved = layout);
          _cancelLayout();
          await goalRepository.reconcile(stats, widget.today);
          await (widgetLoading = _loadWidgets());
        }
        return removal;
      });
      if (mounted && undo != null && draft == null) {
        await offerCreationUndo(context, 'Layout reset', () async {
          if (!mounted || draft != null || saving || !await undo.restore()) {
            return false;
          }
          if (mounted) {
            setState(() {
              saved = null;
              loading = config.overview(windows);
              widgetLoading = _loadWidgets();
            });
            goalRepository.notifyChanged();
          }
          return true;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Could not save layout.')));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget _panel(AnalyticsPanel panel, PeriodStatistics data) => switch (panel) {
    AnalyticsPanel.completion => MetricCard(
      'Task completion',
      percent(data.completion),
      compact: true,
      detail: '${data.tasks.completed} / ${data.tasks.planned} tasks',
    ),
    AnalyticsPanel.adherence => MetricCard(
      'Habit adherence',
      percent(data.adherence),
      compact: true,
      detail:
          '${data.dailyDone + data.weeklyMet} / ${data.dailyDue + data.weeklyDue} daily marks + weekly goals',
    ),
    AnalyticsPanel.completedTrend => Panel(
      'Completed tasks',
      detail: spanLabel(context, span),
      taskTrend(context, stats, span, ChartKind.bar, compact: true),
      titleAction: _widgetMenu(AnalyticsPanel.completedTrend),
      trailingTitleAction: true,
      headerGap: 6,
    ),
    AnalyticsPanel.performance => _performance(),
    AnalyticsPanel.reports =>
      _hasReports(data)
          ? MetricCard(
              'Report consistency',
              percent(data.reportCoverage),
              detail:
                  '${data.requiredReports} / ${data.expectedReports} scheduled reports',
            )
          : const SizedBox.shrink(),
    AnalyticsPanel.board => TaskCompletionBoard(
      stats,
      span,
      widget.openDay,
      titleAction: _widgetMenu(AnalyticsPanel.board),
    ),
    _ => const SizedBox.shrink(),
  };

  bool _hasReports(PeriodStatistics data) =>
      data.expectedReports > 0 ||
      data.reports > 0 ||
      stats.facts.history.daily.values.any(
        (report) => report.completedAt != null,
      );

  Widget _widgetMenu(AnalyticsPanel panel) {
    final pinnable =
        panel == AnalyticsPanel.board || panel == AnalyticsPanel.completedTrend;
    final pinned = pins.any(
      (pin) =>
          pin.definitionId == 'standard:${panel.name}' &&
          pin.onPlatform(OdinLayout.windows),
    );
    return PopupMenuButton<String>(
      tooltip: '${panel.label} options',
      itemBuilder: (_) => [
        if (pinnable)
          PopupMenuItem(
            value: 'pin',
            child: Text(pinned ? 'Unpin from Today' : 'Pin to Today'),
          ),
        const PopupMenuItem(value: 'remove', child: Text('Remove')),
      ],
      onSelected: (action) async {
        switch (action) {
          case 'pin':
            if (pinned) {
              await _writeWidgets(
                () => config.unpinWidget(
                  'standard:${panel.name}',
                  OdinLayout.windows,
                ),
              );
            } else {
              await _pinStandard(
                panel,
                panel == AnalyticsPanel.board
                    ? GeneralSource.taskRate.id
                    : GeneralSource.tasks.id,
              );
            }
          case 'remove':
            final current = saved ?? (await loading).tiles;
            if (!mounted) return;
            try {
              await _togglePanel(current, panel);
            } catch (_) {
              _error('Could not save layout.');
            }
        }
      },
    );
  }

  Widget _performance({bool showMenu = true}) => Panel(
    'Habit performance',
    _habitRows(OdinLayout.todayLimit, expanded: allHabits),
    titleAction: showMenu ? _widgetMenu(AnalyticsPanel.performance) : null,
    trailingTitleAction: true,
    headerGap: 6,
  );

  Widget _habitRows(int limit, {required bool expanded}) {
    final habits = [
      for (final habit in trackers.where((t) => t.kind.habit))
        if (stats.tracker(habit, span) case final value when value.eligible > 0)
          value,
    ];
    if (habits.isEmpty) return const Text('No habits in this period.');
    final rows = Column(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final habit in habits.take(expanded ? habits.length : limit))
          Builder(
            builder: (context) {
              final weeks = habit.weeks.where((week) => week.eligible);
              final rate = habit.tracker.kind == TrackerKind.weekly
                  ? fraction(
                      weeks.where((w) => w.count >= w.target).length,
                      weeks.length,
                    )
                  : fraction(habit.positive, habit.eligible);
              final accent = Theme.of(context).colorScheme.primary;
              return Column(
                spacing: 6,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(habit.tracker.title)),
                      const SizedBox(width: 8),
                      Text(percent(rate), style: TextStyle(color: accent)),
                    ],
                  ),
                  if (rate != null) LinearProgressIndicator(value: rate),
                ],
              );
            },
          ),
      ],
    );
    void toggle() => setState(() => allHabits = !allHabits);
    Widget footer(VoidCallback press) =>
        DisclosureButton(expanded ? 'Show less' : 'Show all', expanded, press);
    if (habits.length <= limit) return rows;
    return expanded
        ? StickyDisclosure(body: rows, collapse: toggle, footer: footer)
        : Column(children: [rows, footer(toggle)]);
  }
}
