import 'dart:convert';

import 'dart:math' as math;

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
import '../tasks/task_dialogs.dart';
import '../today/dashboard.dart';
import '../today/dashboard_layout.dart';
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

enum _Heat {
  completion('Task completion'),
  count('Completed tasks count'),
  habits('Habit adherence'),
  perfect('Perfect days'),
  reports('Report completion'),
  tracker('Selected tracker');

  const _Heat(this.label);
  final String label;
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
  bool hasLegacy = false;
  List<WidgetPlacement> placements = [];
  List<AnalyticsWidgetDefinition> definitions = [];
  final draftDefinitions = <AnalyticsWidgetDefinition>[];
  final draftPins = <String, ChartPin>{};
  Iterable<AnalyticsWidgetDefinition> get allDefinitions => [
    ...definitions,
    ...draftDefinitions,
  ];
  final goals = GlobalKey<GoalsSectionState>();
  late final goalRepository = GoalRepository(widget.db);
  bool galleryOpen = false;
  bool overviewLegacy = false;
  List<ChartPin> pins = [];
  late Future<void> widgetLoading = _loadWidgets();

  @override
  void initState() {
    super.initState();
    config.pinChanges.addListener(_refreshPins);
  }

  @override
  void dispose() {
    config.pinChanges.removeListener(_refreshPins);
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
    final windows = OdinLayout.windows;
    final (
      storedPlacements,
      storedHidden,
      storedDefinitions,
      storedPins,
      storedOrder,
      legacy,
    ) = await (
      config.placements(windows),
      config.hiddenPanels(windows),
      config.definitions(),
      config.pins(),
      config.overviewOrder(windows),
      config.hasLegacyOverview(),
    ).wait;
    if (!mounted) return;
    setState(() {
      if (draftPlacements case final pending?) {
        // Gallery writes are durable immediately, including during Customize.
        // Merge those writes into the draft without replacing its other changes.
        final changed = {
          for (final item in [...placements, ...storedPlacements])
            if (placements.any((old) => old.id == item.id && !old.hidden) !=
                storedPlacements.any(
                  (next) => next.id == item.id && !next.hidden,
                ))
              item.id,
        };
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
      hasLegacy = legacy;
    });
  }

  StatsPeriod period = StatsPeriod.last30;
  DateTime? selectedAnchor;
  DateTime get anchor => selectedAnchor ?? stats.today;
  bool allHabits = false;
  _Heat metric = _Heat.completion;
  String? trackerId;
  bool saving = false;

  Statistics get stats => Statistics.cached(widget.facts, widget.today);
  List<Tracker> get trackers => widget.facts.trackers.trackers;
  Tracker? get tracker =>
      trackers.where((t) => t.id == trackerId).firstOrNull ??
      trackers.firstOrNull;
  DateSpan get span => period.span(anchor, stats.first, stats.today);

  @override
  Widget build(BuildContext context) {
    final range = span;
    return PageControls(
      frame: widget.frame,
      leading: _addMenu(),
      customizeLabel: 'Customize Statistics',
      customize: saving || draft != null ? null : _customize,
      cancel: draft == null || saving ? null : _cancelLayout,
      body: Column(
        spacing: OdinLayout.gap,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (draftPlacements != null) _customizeActions(stats.totals(range)),
          GoalsSection(goalRepository, stats, widget.today, key: goals),
          Text('Statistics', style: Theme.of(context).textTheme.titleLarge),
          _periodControl(range),
          _overview(stats.totals(range)),
        ],
      ),
    );
  }

  Widget _addMenu() => Builder(
    builder: (context) => OutlinedButton(
      onPressed: saving || galleryOpen
          ? null
          : () async {
              final anchor = context.findRenderObject()! as RenderBox;
              final overlay =
                  Navigator.of(context).overlay!.context.findRenderObject()!
                      as RenderBox;
              final location = anchor.localToGlobal(
                anchor.size.bottomLeft(Offset.zero),
                ancestor: overlay,
              );
              final goal = await showMenu<bool>(
                context: context,
                position: RelativeRect.fromSize(
                  location & Size(anchor.size.width, 0),
                  overlay.size,
                ),
                items: const [
                  PopupMenuItem(
                    value: true,
                    child: Row(
                      spacing: 8,
                      children: [Icon(Icons.adjust), Text('Goal')],
                    ),
                  ),
                  PopupMenuItem(
                    value: false,
                    child: Row(
                      spacing: 8,
                      children: [Icon(Icons.bar_chart), Text('Statistic')],
                    ),
                  ),
                ],
              );
              if (!mounted || goal == null || galleryOpen) return;
              setState(() => galleryOpen = true);
              try {
                if (goal) {
                  await goals.currentState?.openGallery();
                } else {
                  await _addWidget();
                }
              } finally {
                if (mounted) setState(() => galleryOpen = false);
              }
            },
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Icon(Icons.add, size: 18),
          Text('Add'),
          Icon(Icons.expand_more, size: 18),
        ],
      ),
    ),
  );

  void _cancelLayout() => setState(() {
    goals.currentState?.cancelLayout();
    draft = null;
    draftDefinitions.clear();
    draftPins.clear();
    draftHiddenPanels = null;
    draftPlacements = null;
    draftOrder = null;
  });

  Future<void> _customize() async {
    if (saving) return;
    try {
      final overview = await loading;
      final current = saved ?? overview.tiles;
      await (
        widgetLoading,
        goals.currentState?.prepareCustomize() ?? Future<void>.value(),
      ).wait;
      if (mounted && draft == null) {
        setState(() {
          overviewLegacy = overview.legacy;
          goals.currentState?.customize();
          draft = [...current];
          draftPlacements = [...placements];
          draftHiddenPanels = [...hiddenPanels];
          draftOrder = _orderedIds([...current, ...hiddenPanels], placements);
        });
      }
    } catch (_) {
      _error('Could not load layout.');
    }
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
      final tiles = draft ?? current;
      return Column(
        spacing: OdinLayout.gap,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (draft == null && saved == null && result.data?.legacy == true)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Using your previous Statistics layout.'),
                TextButton(
                  onPressed: saving
                      ? null
                      : () {
                          setState(
                            () => draft = AnalyticsConfig.overviewDefaults(),
                          );
                          _saveLayout();
                        },
                  child: const Text('Use new Overview'),
                ),
              ],
            ),
          _overviewGrid(tiles, data),
        ],
      );
    },
  );

  Widget _customizeActions(PeriodStatistics data) => CustomizeActions(
    'Customize Statistics',
    cancel: saving ? null : _cancelLayout,
    done: saving ? null : _saveLayout,
    options: [
      CustomizeButton(
        'Add standard goal',
        saving ? null : () => goals.currentState?.standardGoals(),
      ),
      StandardPanelMenu<AnalyticsPanel>(
        enabled: !saving,
        tooltip: 'Show or hide built-in Statistics panels',
        onSelected: (panel) => _togglePanel(draft!, panel),
        items: [
          for (final panel in AnalyticsConfig.generalPanels)
            if (panel != AnalyticsPanel.reports || _hasReports(data))
              CheckedPopupMenuItem(
                value: panel,
                checked: draft!.any((tile) => tile.panel == panel),
                child: Text(switch (panel) {
                  AnalyticsPanel.board => 'Activity Board',
                  AnalyticsPanel.completedTrend => 'Completed tasks chart',
                  _ => panel.label,
                }),
              ),
        ],
      ),
      CustomizeButton(
        'Reset to default',
        saving
            ? null
            : () => setState(() {
                draft = AnalyticsConfig.overviewDefaults();
                draftPlacements = placements
                    .where((item) => item.hidden)
                    .toList();
                draftHiddenPanels = [];
                draftOrder = [];
              }),
      ),
      if (hasLegacy && !overviewLegacy)
        TextButton(
          onPressed: saving
              ? null
              : () async {
                  try {
                    final previous = AnalyticsConfig.activeOverview(
                      await config.layout(),
                    );
                    if (!mounted || draft == null) return;
                    setState(() {
                      draft = previous;
                      draftHiddenPanels?.removeWhere(
                        (item) =>
                            previous.any((tile) => tile.panel == item.panel),
                      );
                      draftOrder = [
                        for (final tile in previous) _panelId(tile.panel),
                        for (final placement in draftPlacements!)
                          _widgetId(placement.id),
                      ];
                    });
                  } catch (_) {
                    _error('Could not load previous layout.');
                  }
                },
          child: const Text('Restore previous layout'),
        ),
    ],
  );

  bool _isStandard(List<AnalyticsTile> tiles) {
    final defaults = AnalyticsConfig.overviewDefaults();
    return tiles.length == defaults.length &&
        tiles.indexed.every((entry) => entry.$2 == defaults[entry.$1]);
  }

  Widget _standardOverview(PeriodStatistics data) => LayoutBuilder(
    builder: (context, box) {
      final defaults = AnalyticsConfig.overviewDefaults();
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final desktop = OdinLayout.windows && box.maxWidth >= 760 * scale;
      final columns = box.maxWidth >= 310 * scale ? 2 : 1;
      final chart = _panel(defaults[3].panel, data);
      final habits = _panel(defaults[4].panel, data);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: OdinLayout.gap,
        children: [
          if (desktop)
            ..._metricRows([
              for (final tile in defaults.take(3)) _panel(tile.panel, data),
            ], 3)
          else ...[
            _panel(defaults.first.panel, data),
            ..._metricRows([
              for (final tile in defaults.skip(1).take(2))
                _panel(tile.panel, data),
            ], columns),
          ],
          if (desktop)
            EqualHeightPanels(
              first: chart,
              second: habits,
              secondWidth: (box.maxWidth - OdinLayout.gap) / 3,
            )
          else ...[
            chart,
            habits,
          ],
        ],
      );
    },
  );

  Iterable<Widget> _metricRows(List<Widget> cards, int columns) sync* {
    for (var index = 0; index < cards.length; index += columns) {
      final row = cards.skip(index).take(columns);
      yield IntrinsicHeight(
        child: Row(
          spacing: OdinLayout.gap,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final card in row) Expanded(child: card),
            for (var unused = row.length; unused < columns; unused++)
              const Spacer(),
          ],
        ),
      );
    }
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
      final next = AnalyticsConfig.visiblyPlace(
        current,
        existing,
        visible: true,
      );
      final added = _placementFor(next, existing.id)!;
      await config.savePlacements(windows, next);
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
        return true;
      });
    });
  }

  Future<void> _removeWidget(String id) async {
    if (draftPlacements case final pending?) {
      setState(
        () => draftPlacements = pending.where((item) => item.id != id).toList(),
      );
      return;
    }
    final keep = pins.any((pin) => pin.definitionId == id)
        ? await choosePinnedCardFate(
            context,
            entity: 'widget',
            action: 'Remove',
          )
        : true;
    if (!mounted || keep == null) return;
    await _withRemovalUndo(() async {
      final removal = await config.removeWidgets(OdinLayout.windows, {
        id,
      }, removeToday: !keep);
      if (mounted) await (widgetLoading = _loadWidgets());
      return removal;
    });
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
              view == WidgetView.line &&
              source.tracker?.kind == TrackerKind.limit,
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
    final removed = hidden.where((tile) => tile.panel == panel).firstOrNull;
    final nextHidden = [
      for (final tile in hidden)
        if (tile.panel != panel) tile,
      ?visible,
    ];
    final next = [
      for (final tile in layout)
        if (tile.panel != panel) tile,
      if (visible == null) removed ?? (panel: panel, width: PanelWidth.single),
    ];
    final nextOrder = _orderedIds([
      ...layout,
      ...hidden,
      if (visible == null && removed == null) next.last,
    ], draftPlacements ?? placements);
    next.sort(
      (a, b) => nextOrder
          .indexOf(_panelId(a.panel))
          .compareTo(nextOrder.indexOf(_panelId(b.panel))),
    );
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
    String? sourceId,
    ChartKind? chart,
    WidgetView? view,
    AnalyticsWidgetDefinition? existing,
    WidgetPlacement? placement,
    bool directPin = false,
  }) async {
    if (saving) return;
    final existingPin = existing == null
        ? null
        : await config.pinFor(existing.id, OdinLayout.windows);
    if (!mounted) return;
    final edit = await editAnalyticsWidget(
      context,
      stats,
      span,
      period,
      sourceId: sourceId,
      chart: chart,
      initialView: view,
      existing: existing,
      placement: placement,
      todayPin: existingPin,
      fixedPresetCalculation: existing == null || _isCanonicalPreset(existing),
      directPin: directPin,
    );
    if (!mounted || edit == null) return;
    final definition = edit.definition;
    final pin = edit.pin;
    final draftIndex = draftDefinitions.indexWhere(
      (item) => item.id == definition.id,
    );
    final place = existing == null && !directPin;
    if (draftPlacements != null && (place || draftIndex >= 0)) {
      setState(() {
        if (draftIndex >= 0) {
          draftDefinitions[draftIndex] = definition;
        } else {
          draftDefinitions.add(definition);
          draftPlacements!.add(WidgetPlacement.forDefinition(definition));
        }
        if (pin != null) draftPins[definition.id] = pin;
      });
      return;
    }
    await _writeWidgets(
      () => config.saveWidget(
        definition,
        placeOnWindows: place ? OdinLayout.windows : null,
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

  Future<void> _changePlacements(List<WidgetPlacement> next) async {
    if (draftPlacements != null) {
      setState(() => draftPlacements = next);
    } else {
      await _writeWidgets(
        () => config.savePlacements(OdinLayout.windows, next),
      );
    }
  }

  String _panelId(AnalyticsPanel panel) => 'panel:${panel.name}';
  String _widgetId(String id) => 'widget:$id';

  List<String> _orderedIds(
    List<AnalyticsTile> tiles,
    List<WidgetPlacement> current,
  ) {
    final remaining = {
      for (final tile in tiles) _panelId(tile.panel),
      for (final placement in current) _widgetId(placement.id),
    };
    return [
      for (final id in draftOrder ?? order)
        if (remaining.remove(id)) id,
      ...remaining,
    ];
  }

  void _moveOverview(String id, int offset) => setState(() {
    final current = _orderedIds(draft!, draftPlacements!);
    final index = current.indexOf(id);
    current.insert(index + offset, current.removeAt(index));
    final visible = current.toSet();
    final iterator = current.iterator;
    draftOrder = [
      for (final item in _orderedIds([
        ...draft!,
        ...?draftHiddenPanels,
      ], draftPlacements!))
        if (visible.contains(item) && iterator.moveNext())
          iterator.current
        else
          item,
    ];
  });

  List<PopupMenuEntry<String>> _moveMenu(String id) {
    final current = _orderedIds(draft!, draftPlacements!);
    final index = current.indexOf(id);
    return [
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
    ];
  }

  List<PanelWidth> _widths(bool metric) => [
    if (metric) PanelWidth.single,
    if (OdinLayout.windows) PanelWidth.wide,
    PanelWidth.full,
  ];

  Widget _overviewGrid(List<AnalyticsTile> tiles, PeriodStatistics data) =>
      FutureBuilder(
        future: widgetLoading,
        builder: (context, result) {
          final current = draftPlacements ?? placements;
          final ids = _orderedIds(tiles, current);
          final standard =
              draft == null &&
              _isStandard(tiles) &&
              tiles.indexed.every(
                (entry) => ids[entry.$1] == _panelId(entry.$2.panel),
              );
          final cards =
              <String, ({Widget child, PanelWidth width, bool compact})>{
                if (!standard)
                  for (final (index, tile) in tiles.indexed)
                    _panelId(tile.panel): (
                      width: tile.width,
                      compact: tile.panel.compact,
                      child: draft == null
                          ? _panel(tile.panel, data)
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _panelControls(index, tile),
                                IgnorePointer(child: _panel(tile.panel, data)),
                              ],
                            ),
                    ),
                for (final (index, placement) in current.indexed)
                  if (!placement.hidden || draftPlacements != null)
                    _widgetId(placement.id): _overviewCard(current, index),
              };
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: OdinLayout.gap,
            children: [
              if (standard) _standardOverview(data),
              if (result.hasError)
                TextButton(
                  onPressed: () => setState(() {
                    widgetLoading = _loadWidgets();
                  }),
                  child: const Text('Could not load saved widgets. Retry'),
                ),
              if (cards.isNotEmpty)
                LayoutBuilder(
                  builder: (context, box) {
                    final scale = MediaQuery.textScalerOf(context).scale(1);
                    final columns =
                        OdinLayout.windows && box.maxWidth >= 760 * scale
                        ? 4
                        : box.maxWidth >= 310 * scale
                        ? 2
                        : 1;
                    return Wrap(
                      spacing: OdinLayout.gap,
                      runSpacing: OdinLayout.gap,
                      children: [
                        for (final id in ids)
                          if (cards[id] case final card?)
                            SizedBox(
                              key: ValueKey(id),
                              width: _cardWidth(
                                box.maxWidth,
                                columns,
                                card.width,
                                card.compact,
                              ),
                              child: card.child,
                            ),
                      ],
                    );
                  },
                ),
            ],
          );
        },
      );

  ({Widget child, PanelWidth width, bool compact}) _overviewCard(
    List<WidgetPlacement> current,
    int index,
  ) {
    final placement = current[index];
    final definition = allDefinitions
        .where((item) => item.id == placement.id)
        .firstOrNull;
    final menu = definition == null
        ? null
        : _savedMenu(definition, current, index);
    final card = definition == null
        ? Panel(
            'Widget unavailable',
            TextButton(
              onPressed: () => _changePlacements([...current]..removeAt(index)),
              child: const Text('Remove'),
            ),
          )
        : placement.hidden
        ? Panel(
            _definitionTitle(definition),
            const Text('Hidden'),
            titleAction: menu,
          )
        : AnalyticsWidgetCard(
            definition,
            stats,
            placement.resolve(definition, stats, span),
            placement.effectivePeriod(definition, period),
            placementPeriod: placement.period,
            placementRange: placement.range,
            followsPage: placement.followPage,
            actions: menu,
            openDay: widget.openDay,
            openTrackerDay: widget.openTrackerDay,
          );
    return (
      child: card,
      width: placement.width,
      compact: definition?.view == WidgetView.metric,
    );
  }

  double _cardWidth(
    double available,
    int columns,
    PanelWidth width,
    bool compact,
  ) {
    if (width == PanelWidth.full || columns == 1 || columns == 2 && !compact) {
      return available;
    }
    final units = width == PanelWidth.single && compact ? 1 : 2;
    return (available + OdinLayout.gap) * units / columns - OdinLayout.gap;
  }

  Widget _savedMenu(
    AnalyticsWidgetDefinition definition,
    List<WidgetPlacement> current,
    int index,
  ) {
    final placement = current[index];
    final id = _widgetId(placement.id);
    final editing = draftPlacements != null;
    final pin = pins
        .where(
          (pin) =>
              pin.definitionId == definition.id &&
              pin.onPlatform(OdinLayout.windows),
        )
        .firstOrNull;
    return PopupMenuButton<String>(
      tooltip: '${_definitionTitle(definition)} options',
      enabled: !saving,
      itemBuilder: (_) => [
        if (!editing) ...[
          const PopupMenuItem(value: 'edit', child: Text('Edit widget')),
          PopupMenuItem(
            value: 'pin',
            child: Text(pin == null ? 'Pin to Today' : 'Unpin from Today'),
          ),
        ] else ...[
          for (final width in _widths(definition.view == WidgetView.metric))
            CheckedPopupMenuItem(
              value: width.name,
              checked: placement.width == width,
              child: Text(width.label),
            ),
          ..._moveMenu(id),
        ],
        const PopupMenuItem(value: 'remove', child: Text('Remove')),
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
              ),
            );
          case 'earlier':
          case 'later':
            _moveOverview(id, action == 'earlier' ? -1 : 1);
          case 'remove':
            await _removeWidget(placement.id);
          default:
            final next = [...current];
            next[index] = placement.copyWith(
              width: PanelWidth.values.byName(action),
            );
            await _changePlacements(next);
        }
      },
    );
  }

  Widget _panelControls(int index, AnalyticsTile tile) => Material(
    color: context.odin.raised,
    child: Row(
      children: [
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            tile.panel.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        PopupMenuButton<String>(
          tooltip: 'Customize ${tile.panel.label}',
          enabled: !saving,
          onSelected: (action) {
            switch (action) {
              case 'earlier':
              case 'later':
                _moveOverview(
                  _panelId(tile.panel),
                  action == 'earlier' ? -1 : 1,
                );
              case 'hide':
                _togglePanel(draft!, tile.panel);
              default:
                setState(
                  () => draft![index] = (
                    panel: tile.panel,
                    width: PanelWidth.values.byName(action),
                  ),
                );
            }
          },
          itemBuilder: (_) => [
            ..._moveMenu(_panelId(tile.panel)),
            for (final width in _widths(tile.panel.compact))
              CheckedPopupMenuItem(
                value: width.name,
                checked: width == tile.width,
                child: Text(width.label),
              ),
            const PopupMenuItem(value: 'hide', child: Text('Hide panel')),
          ],
        ),
      ],
    ),
  );

  Future<void> _saveLayout() async {
    if (saving || draft == null) return;
    final layout = [...draft!];
    final newDefinitions = [
      for (final definition in draftDefinitions)
        if (draftPins.containsKey(definition.id) ||
            (draftPlacements ?? []).any(
              (placement) => placement.id == definition.id && !placement.hidden,
            ))
          definition,
    ];
    final pendingIds = draftDefinitions.map((item) => item.id).toSet();
    final keptIds = newDefinitions.map((item) => item.id).toSet();
    final nextPlacements = draftPlacements == null
        ? null
        : [
            for (final item in draftPlacements!)
              if (!pendingIds.contains(item.id) || keptIds.contains(item.id))
                item,
          ];
    final removed = nextPlacements == null
        ? <String>{}
        : {
            for (final item in placements)
              if (!item.hidden &&
                  !nextPlacements.any(
                    (next) => next.id == item.id && !next.hidden,
                  ))
                item.id,
          };
    final nextHidden = draftHiddenPanels;
    final nextOrder = draftOrder == null
        ? null
        : _orderedIds([...layout, ...?nextHidden], nextPlacements!);
    setState(() => saving = true);
    try {
      await _withRemovalUndo(() async {
        final removal = await config.db.transaction(() async {
          await config.saveOverview(OdinLayout.windows, layout);
          if (nextHidden != null) {
            await config.saveHiddenPanels(OdinLayout.windows, nextHidden);
          }
          if (nextPlacements == null) return null;
          final removal = await config.removeWidgets(
            OdinLayout.windows,
            removed,
          );
          for (final definition in newDefinitions) {
            await config.saveWidget(definition, pin: draftPins[definition.id]);
          }
          await config.savePlacements(OdinLayout.windows, nextPlacements);
          await config.saveOverviewOrder(OdinLayout.windows, nextOrder ?? []);
          await goals.currentState?.saveLayout();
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
    AnalyticsPanel.perfect => MetricCard(
      'Perfect days',
      '${data.perfect}',
      compact: true,
      detail: 'of ${data.days} elapsed days',
    ),
    AnalyticsPanel.completedTrend => Panel(
      'Completed tasks',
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
    AnalyticsPanel.board => _board(data),
    _ => const SizedBox.shrink(),
  };

  bool _hasReports(PeriodStatistics data) =>
      data.expectedReports > 0 ||
      data.reports > 0 ||
      stats.facts.history.daily.values.any(
        (report) => report.completedAt != null,
      );

  Widget _widgetMenu(AnalyticsPanel panel) => PopupMenuButton<String>(
    tooltip: '${panel.label} options',
    itemBuilder: (_) => [
      if (panel == AnalyticsPanel.completedTrend)
        const PopupMenuItem(value: 'pin', child: Text('Pin to Today')),
      const PopupMenuItem(value: 'remove', child: Text('Remove')),
    ],
    onSelected: (action) async {
      switch (action) {
        case 'pin':
          await _editWidget(
            sourceId: GeneralSource.tasks.id,
            chart: ChartKind.bar,
            directPin: true,
          );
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

  Widget _board(PeriodStatistics data) {
    final available = _Heat.values
        .where(
          (item) =>
              (item != _Heat.reports ||
                  data.expectedReports > 0 ||
                  data.reports > 0) &&
              (item != _Heat.tracker || tracker != null),
        )
        .toList();
    final selected = available.contains(metric) ? metric : _Heat.completion;
    final boardSpan = span;
    final maxCount = selected == _Heat.count
        ? stats.facts.tasks
              .between(boardSpan.start, boardSpan.end)
              .entries
              .where((e) => inSpan(e.key, boardSpan))
              .fold(1, (n, e) => math.max(n, stats.day(e.key).completeTasks))
        : 1;
    final scale = switch (selected) {
      _Heat.completion || _Heat.habits => '0% to 100%',
      _Heat.count => '0 to $maxCount completed tasks',
      _Heat.perfect => 'Planned day to perfect day',
      _Heat.reports => 'Missing report to recorded report',
      _Heat.tracker => 'Lowest to highest value, or recorded mark',
    };
    return Column(
      spacing: 8,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<_Heat>(
          isExpanded: true,
          key: ValueKey(selected),
          initialValue: selected,
          decoration: const InputDecoration(labelText: 'Activity metric'),
          items: [
            for (final item in available)
              DropdownMenuItem(value: item, child: Text(item.label)),
          ],
          onChanged: (item) => setState(() => metric = item!),
        ),
        if (selected == _Heat.tracker) _trackerPicker(),
        Text(
          'Selected · ${spanLabel(context, boardSpan)}',
          style: TextStyle(color: context.odin.secondary),
        ),
        PagedActivityBoard(
          stats,
          boardSpan,
          selected == _Heat.tracker
              ? widget.openTrackerDay ?? widget.openDay
              : widget.openDay,
          (date) => _cell(selected, date, maxCount, boardSpan),
          '· Future   — No plan   ◦ No data   F Frozen\n'
          '$scale · Hold a cell for details',
        ),
      ],
    );
  }

  HeatDatum _cell(
    _Heat selected,
    DateTime date,
    int maxCount,
    DateSpan boardSpan,
  ) {
    if (date.isAfter(stats.today)) {
      return (status: 'Future', intensity: null, marker: '·');
    }
    if (!inSpan(date, boardSpan)) {
      return (status: 'Outside board period', intensity: null, marker: ' ');
    }
    final summary = stats.day(date);
    final condition = widget.facts.trackers.conditions(date);
    final plan = stats.facts.tasks.completionOn(date);
    final due = summary.requiredHabits;
    double? intensity;
    var status = '';
    switch (selected) {
      case _Heat.completion:
        intensity = plan;
        status = plan == null
            ? (date.isBefore(stats.first) ? 'No data' : 'No plan')
            : percent(plan);
      case _Heat.count:
        intensity = plan == null ? null : summary.completeTasks / maxCount;
        status = plan == null
            ? 'No plan'
            : '${summary.completeTasks} completed';
      case _Heat.habits:
        intensity = fraction(
          due.where((t) => widget.facts.trackers.value(t, date) == true).length,
          due.length,
        );
        status = intensity == null
            ? 'No eligible daily habits'
            : percent(intensity);
      case _Heat.perfect:
        final perfect =
            summary.status(stats.today, widget.facts.history.firstUse) ==
            DayStatus.perfect;
        intensity = plan == null
            ? null
            : perfect
            ? 1
            : 0;
        status = plan == null
            ? 'No plan'
            : perfect
            ? 'Perfect day'
            : 'Not a perfect day';
      case _Heat.reports:
        intensity = summary.completed
            ? 1
            : summary.reviewRequired
            ? 0
            : null;
        status = summary.completed
            ? 'Report recorded'
            : summary.reviewRequired
            ? 'Report missing'
            : 'Review off';
      case _Heat.tracker:
        final item = tracker!;
        final value = item.covers(date)
            ? stats.facts.trackers.value(item, date)
            : null;
        final values = stats.tracker(item, boardSpan);
        if (value is bool) intensity = value ? 1 : 0;
        if (value is String) intensity = 1;
        if (value is num) {
          final low = values.minimum ?? 0;
          final high = values.maximum ?? low;
          intensity = high == low
              ? (value == 0 ? 0 : 1)
              : (value - low) / (high - low);
        }
        status =
            '${item.title} · ${value == null
                ? 'No entry'
                : item.kind == TrackerKind.time
                ? timeOfDay(value as int).format(context)
                : value}';
    }
    final marker = condition.frozen
        ? 'F'
        : intensity != null
        ? ''
        : status == 'No plan'
        ? '—'
        : '◦';
    if (condition.frozen) status = 'Frozen · $status';
    return (status: status, intensity: intensity, marker: marker);
  }

  Widget _trackerPicker() => DropdownButtonFormField<String>(
    key: ValueKey(tracker?.id),
    initialValue: tracker?.id,
    isExpanded: true,
    decoration: const InputDecoration(labelText: 'Tracker'),
    items: [
      for (final item in trackers)
        DropdownMenuItem(
          value: item.id,
          child: Text(
            '${item.title}${item.archived == null ? '' : ' (Archived)'}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ],
    onChanged: (id) => setState(() => trackerId = id),
  );
}
