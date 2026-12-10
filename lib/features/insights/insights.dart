import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../core/persistence/database.dart';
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
import 'computed_source_editor.dart';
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
    super.key,
  });
  final ReviewFacts facts;
  final DateTime today;
  final ValueChanged<DateTime> openDay;
  final OdinDatabase db;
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
  NavigatorState? galleryNavigator;
  List<ChartPin> pins = [];
  List<ComputedSource> computed = [];
  late Future<void> widgetLoading = _loadWidgets();

  Future<void> _loadWidgets() async {
    final windows = OdinLayout.windows;
    final (
      storedPlacements,
      storedHidden,
      storedDefinitions,
      storedPins,
      storedComputed,
      storedOrder,
      legacy,
    ) = await (
      config.placements(windows),
      config.hiddenPanels(windows),
      config.definitions(),
      config.pins(),
      config.computedSources(),
      config.overviewOrder(windows),
      config.hasLegacyOverview(),
    ).wait;
    if (!mounted) return;
    setState(() {
      placements = storedPlacements;
      hiddenPanels = storedHidden;
      definitions = storedDefinitions;
      pins = storedPins;
      computed = storedComputed;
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
    return LayoutBuilder(
      builder: (context, box) {
        final wide = OdinLayout.windows && box.maxWidth >= 770;
        return Column(
          spacing: OdinLayout.gap,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: wide ? WrapAlignment.spaceBetween : WrapAlignment.end,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (wide) SizedBox(width: 248, child: _periodControl(range)),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (draft == null)
                      IconButton(
                        tooltip: 'Customize Insights',
                        icon: const Icon(Icons.tune),
                        onPressed: saving ? null : _customize,
                      ),
                    OutlinedButton.icon(
                      onPressed: saving ? null : _addWidget,
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('Add widget'),
                    ),
                  ],
                ),
              ],
            ),
            if (!wide) _periodControl(range),
            _overview(stats.totals(range)),
          ],
        );
      },
    );
  }

  Future<void> _customize() async {
    if (saving) return;
    try {
      final current = saved ?? (await loading).tiles;
      await widgetLoading;
      if (mounted && draft == null) {
        setState(() {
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
      decoration: BoxDecoration(
        color: surface,
        border: Border.all(color: border),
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
                      style: const TextStyle(color: secondary, fontSize: 12),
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
          if (draft != null)
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: saving
                      ? null
                      : () => setState(() {
                          draft = AnalyticsConfig.overviewDefaults();
                          draftPlacements = [];
                          draftHiddenPanels = [];
                          draftOrder = [];
                        }),
                  child: const Text('Reset to default'),
                ),
                TextButton(
                  onPressed: saving
                      ? null
                      : () => setState(() {
                          draft = null;
                          draftDefinitions.clear();
                          draftPins.clear();
                          draftHiddenPanels = null;
                          draftPlacements = null;
                          draftOrder = null;
                        }),
                  child: const Text('Cancel'),
                ),
                if (hasLegacy && result.data?.legacy != true)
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
                                  (item) => previous.any(
                                    (tile) => tile.panel == item.panel,
                                  ),
                                );
                                draftOrder = [
                                  for (final tile in previous)
                                    _panelId(tile.panel),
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
                FilledButton(
                  onPressed: saving ? null : _saveLayout,
                  child: const Text('Done'),
                ),
              ],
            )
          else if (saved == null && result.data?.legacy == true)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Using your previous Insights layout.'),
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
    if (saving || galleryNavigator != null) return;
    try {
      final current = saved ?? (await loading).tiles;
      await widgetLoading;
      if (!mounted || galleryNavigator != null) return;
      final data = stats.totals(span);
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) {
          galleryNavigator = Navigator.of(context);
          return WidgetGallery(
            templates: () => _templateEntries(current, data),
            savedWidgets: _savedEntries,
            createWidget: _editWidget,
            createGoal: () => _editWidget(view: WidgetView.goal),
          );
        },
      );
    } catch (_) {
      _error('Could not open widget gallery.');
    } finally {
      galleryNavigator = null;
    }
  }

  List<GalleryEntry> _savedEntries() => [
    for (final definition in allDefinitions)
      if (!_isCanonicalPreset(definition))
        (
          name: _definitionTitle(definition),
          description: [
            resolveWidgetSource(stats, definition.sourceId, computed)?.title ??
                'Source unavailable',
            definition.view.label,
            definition.period == StatsPeriod.custom && definition.range != null
                ? spanLabel(context, definition.range!)
                : definition.period?.label ?? 'Use page period',
          ].join(' · '),
          icon: _galleryIcon(definition.view),
          value: null,
          added: _isShown(definition.id),
          toggle: () => _toggleWidget(definition),
          open: () => _editWidget(existing: definition),
        ),
  ];

  bool _isShown(String id) =>
      (draftPlacements ?? placements).any((p) => p.id == id && !p.hidden);

  Future<void> _toggleWidget(AnalyticsWidgetDefinition definition) async {
    final visible = !_isShown(definition.id);
    final pending = draftPlacements;
    if (pending != null) {
      setState(() {
        draftPlacements = AnalyticsConfig.visiblyPlace(
          pending,
          definition,
          visible: visible,
        );
      });
    } else {
      final next = await config.setWidgetVisibility(
        OdinLayout.windows,
        definition,
        visible: visible,
      );
      if (mounted) setState(() => placements = next);
    }
  }

  GalleryTemplates _templateEntries(
    List<AnalyticsTile> current,
    PeriodStatistics data,
  ) {
    final layout = draft ?? saved ?? current;
    GallerySource trackerSource(Tracker tracker) => (
      id: tracker.id,
      name: tracker.title,
      description: tracker.archived == null
          ? tracker.kind.label
          : '${tracker.kind.label} · Archived',
      icon: tracker.icon,
      archived: tracker.archived != null,
      available: true,
      presets: () => _sourceTemplates(WidgetSource.tracker(tracker)),
    );
    return (
      general: [
        for (final panel in AnalyticsConfig.generalPanels)
          if (panel != AnalyticsPanel.reports || _hasReports(data))
            (
              name: switch (panel) {
                AnalyticsPanel.board => 'Activity Board',
                AnalyticsPanel.completedTrend => 'Completed tasks chart',
                _ => panel.label,
              },
              description: switch (panel) {
                AnalyticsPanel.board => 'Daily activity and recorded values',
                AnalyticsPanel.completion =>
                  'Percentage of planned tasks completed',
                AnalyticsPanel.adherence =>
                  'Daily marks and weekly habit goals',
                AnalyticsPanel.perfect => 'Number of perfect days',
                AnalyticsPanel.completedTrend => 'Completed tasks over time',
                AnalyticsPanel.performance => 'Performance by habit',
                AnalyticsPanel.reports => 'Consistency of completed reports',
                _ => '',
              },
              icon: switch (panel) {
                AnalyticsPanel.board => Icons.grid_on,
                AnalyticsPanel.completedTrend => Icons.bar_chart,
                _ => Icons.analytics_outlined,
              },
              value: switch (panel) {
                AnalyticsPanel.completion => () => percent(data.completion),
                AnalyticsPanel.adherence => () => percent(data.adherence),
                AnalyticsPanel.perfect => () => '${data.perfect}',
                AnalyticsPanel.reports => () => percent(data.reportCoverage),
                _ => null,
              },
              added: layout.any((tile) => tile.panel == panel),
              toggle: () => _togglePanel(layout, panel),
              open: null,
            ),
      ],
      active: [
        for (final tracker in trackers)
          if (tracker.archived == null) trackerSource(tracker),
      ],
      archived: [
        for (final tracker in trackers)
          if (tracker.archived != null) trackerSource(tracker),
      ],
      combined: [
        for (final item in computed)
          (
            id: item.sourceId,
            name: item.title,
            description: item.operands(stats) == null
                ? 'Source trackers unavailable'
                : item.operation.label,
            icon: TrackerIcon.sigma,
            archived: false,
            available: item.operands(stats) != null,
            presets: () {
              final source = resolveWidgetSource(
                stats,
                item.sourceId,
                computed,
              );
              return source == null ? [] : _sourceTemplates(source);
            },
          ),
      ],
    );
  }

  bool _isCanonicalPreset(AnalyticsWidgetDefinition definition) {
    final source = resolveWidgetSource(stats, definition.sourceId, computed);
    if (source == null) return false;
    return trackerPresets(source).any(
      (preset) =>
          definition.presetKey ==
          '${source.id}:${preset.view.name}:${preset.measure.name}',
    );
  }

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
    final restored = allDefinitions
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
      added: restored != null && _isShown(restored.id),
      toggle: () async {
        if (restored != null) {
          await _toggleWidget(restored);
          return;
        }
        final definition = AnalyticsWidgetDefinition(
          sourceId: source.id,
          view: view,
          measure: measure,
          title: '${source.title} · $label',
          presetKey: key,
          showLimit:
              view == WidgetView.line &&
              source.tracker?.kind == TrackerKind.limit,
        );
        if (draftPlacements != null) {
          setState(() {
            draftDefinitions.add(definition);
            draftPlacements!.add(WidgetPlacement.forDefinition(definition));
          });
        } else {
          await config.addPreset(OdinLayout.windows, definition);
          if (mounted) await (widgetLoading = _loadWidgets());
        }
      },
      open: null,
    );
  }

  IconData _galleryIcon(WidgetView view) => switch (view) {
    WidgetView.metric => Icons.pin_outlined,
    WidgetView.bar || WidgetView.distribution => Icons.bar_chart,
    WidgetView.board || WidgetView.heatmap => Icons.grid_on,
    WidgetView.journal => Icons.notes,
    WidgetView.comparison || WidgetView.history => Icons.table_chart_outlined,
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

  Future<ComputedSource?> _saveCombined([ComputedSource? existing]) async {
    final result = await createComputedSource(
      context,
      stats,
      span,
      existing: existing,
    );
    if (!mounted || result == null) return null;
    try {
      await config.addComputedSource(result);
      if (mounted) await (widgetLoading = _loadWidgets());
      return result;
    } catch (_) {
      _error('Could not save combined source.');
      return null;
    }
  }

  String _definitionTitle(AnalyticsWidgetDefinition definition) => definition
      .displayTitle(resolveWidgetSource(stats, definition.sourceId, computed));

  Future<void> _editWidget({
    String? sourceId,
    ChartKind? chart,
    WidgetView? view,
    AnalyticsWidgetDefinition? existing,
    bool directPin = false,
  }) async {
    if (saving) return;
    final edit = await editAnalyticsWidget(
      context,
      stats,
      span,
      period,
      sourceId: sourceId,
      chart: chart,
      initialView: view,
      existing: existing,
      directPin: directPin,
      computed: computed,
      editCombined: _saveCombined,
      removeCombined: _removeCombined,
    );
    if (!mounted || edit == null) return;
    final definition = edit.definition;
    final pin = edit.alsoPin || directPin
        ? await chooseWidgetPin(context, definition, stats)
        : null;
    if (!mounted || ((edit.alsoPin || directPin) && pin == null)) return;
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
                  onPressed: () =>
                      setState(() => widgetLoading = _loadWidgets()),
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
              child: const Text('Remove from Overview'),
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
            computed: computed,
            actions: menu,
            openDay: widget.openDay,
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
              pin.platform == AnalyticsConfig.platformName(OdinLayout.windows),
        )
        .firstOrNull;
    return PopupMenuButton<String>(
      tooltip: '${_definitionTitle(definition)} options',
      enabled: !saving,
      itemBuilder: (_) => [
        if (!editing) ...[
          const PopupMenuItem(value: 'edit', child: Text('Edit widget')),
          const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
          const PopupMenuItem(value: 'expand', child: Text('Expand')),
          if (pin == null)
            const PopupMenuItem(value: 'pin', child: Text('Pin to Today'))
          else ...[
            const PopupMenuItem(
              value: 'pin',
              child: Text('Edit Today placement'),
            ),
            const PopupMenuItem(
              value: 'unpin',
              child: Text('Unpin from Today'),
            ),
          ],
        ] else ...[
          for (final width in _widths(definition.view == WidgetView.metric))
            CheckedPopupMenuItem(
              value: width.name,
              checked: placement.width == width,
              child: Text(width.label),
            ),
          if (definition.view != WidgetView.goal)
            const PopupMenuItem(
              value: 'period',
              child: Text('Set placement period'),
            ),
          ..._moveMenu(id),
        ],
        PopupMenuItem(
          value: 'hide',
          child: Text(placement.hidden ? 'Show widget' : 'Hide widget'),
        ),
        const PopupMenuItem(
          value: 'remove',
          child: Text('Remove from Overview'),
        ),
      ],
      onSelected: (action) async {
        switch (action) {
          case 'edit':
            await _editWidget(existing: definition);
          case 'duplicate':
            await _writeWidgets(
              () => config.saveWidget(
                definition.duplicate(),
                placeOnWindows: OdinLayout.windows,
              ),
            );
          case 'pin':
            final selected = await chooseWidgetPin(
              context,
              definition,
              stats,
              existing: pin,
            );
            if (mounted && selected != null) {
              await _writeWidgets(
                () => config.saveWidget(definition, pin: selected),
              );
            }
          case 'unpin':
            await _writeWidgets(
              () => config.unpinWidget(definition.id, OdinLayout.windows),
            );
          case 'expand':
            await showDialog<void>(
              context: context,
              builder: (context) => AnalyticsDialog(
                title: _definitionTitle(definition),
                width: 720,
                content: AnalyticsWidgetCard(
                  definition,
                  stats,
                  placement.resolve(definition, stats, span),
                  placement.effectivePeriod(definition, period),
                  placementPeriod: placement.period,
                  placementRange: placement.range,
                  computed: computed,
                  openDay: (date) {
                    Navigator.pop(context);
                    widget.openDay(date);
                  },
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            );
          case 'period':
            final result = await chooseOverviewPeriod(context, placement);
            if (!mounted || result == null || draftPlacements == null) return;
            final next = [...current]..[index] = result;
            await _changePlacements(next);
          case 'earlier':
          case 'later':
            _moveOverview(id, action == 'earlier' ? -1 : 1);
          default:
            final next = [...current];
            switch (action) {
              case 'hide':
                next[index] = placement.copyWith(hidden: !placement.hidden);
              case 'remove':
                next.removeAt(index);
              default:
                next[index] = placement.copyWith(
                  width: PanelWidth.values.byName(action),
                );
            }
            await _changePlacements(next);
        }
      },
    );
  }

  Widget _panelControls(int index, AnalyticsTile tile) => Material(
    color: raised,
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
    final nextHidden = draftHiddenPanels;
    final nextOrder = draftOrder == null
        ? null
        : _orderedIds([...layout, ...?nextHidden], nextPlacements!);
    setState(() => saving = true);
    try {
      await config.db.transaction(() async {
        await config.saveOverview(OdinLayout.windows, layout);
        if (nextHidden != null) {
          await config.saveHiddenPanels(OdinLayout.windows, nextHidden);
        }
        if (nextPlacements case final next?) {
          for (final definition in newDefinitions) {
            await config.saveWidget(definition, pin: draftPins[definition.id]);
          }
          await config.savePlacements(OdinLayout.windows, next);
          await config.saveOverviewOrder(OdinLayout.windows, nextOrder ?? []);
        }
      });
      if (mounted) {
        setState(() {
          saved = layout;
          definitions = [...definitions, ...newDefinitions];
          hiddenPanels = nextHidden ?? hiddenPanels;
          if (draftPins.isNotEmpty) {
            final nextPins = draftPins.values.toList();
            pins = [
              for (final pin in pins)
                if (!nextPins.any(
                  (item) =>
                      item.definitionId == pin.definitionId &&
                      item.platform == pin.platform,
                ))
                  pin,
              ...nextPins,
            ];
          }
          draftDefinitions.clear();
          draftPins.clear();
          draftHiddenPanels = null;
          draft = null;
          placements = nextPlacements ?? placements;
          if (nextOrder != null) order = nextOrder;
          draftPlacements = null;
          draftOrder = null;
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
      const PopupMenuItem(value: 'expand', child: Text('Expand')),
      if (panel == AnalyticsPanel.completedTrend)
        const PopupMenuItem(value: 'pin', child: Text('Pin to Today')),
      const PopupMenuItem(value: 'hide', child: Text('Hide widget')),
    ],
    onSelected: (action) async {
      switch (action) {
        case 'pin':
          await _editWidget(
            sourceId: GeneralSource.tasks.id,
            chart: ChartKind.bar,
            directPin: true,
          );
        case 'expand':
          await showDialog<void>(
            context: context,
            builder: (context) => AnalyticsDialog(
              title: panel.label,
              width: 660,
              content: panel == AnalyticsPanel.performance
                  ? _habitRows(
                      OdinLayout.todayLimit,
                      expanded: true,
                      canToggle: false,
                    )
                  : taskTrend(context, stats, span, ChartKind.bar),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ],
            ),
          );
        case 'hide':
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

  Widget _habitRows(
    int limit, {
    required bool expanded,
    bool canToggle = true,
  }) {
    final habits = [
      for (final habit in trackers.where((t) => t.kind.habit))
        if (stats.tracker(habit, span) case final value when value.eligible > 0)
          value,
    ];
    if (habits.isEmpty) return const Text('No habits in this period.');
    return Column(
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
                  if (rate != null)
                    LinearProgressIndicator(value: rate, minHeight: 5),
                ],
              );
            },
          ),
        if (habits.length > limit && canToggle)
          Center(
            child: TextButton(
              onPressed: () => setState(() => allHabits = !allHabits),
              child: Text(expanded ? 'Show less' : 'Show all'),
            ),
          ),
      ],
    );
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
          style: const TextStyle(color: secondary),
        ),
        PagedActivityBoard(
          stats,
          boardSpan,
          widget.openDay,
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

  Future<bool> _removeCombined(ComputedSource source) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove combined source?'),
        content: const Text(
          'Widgets using this source will show Source unavailable.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;
    try {
      await config.removeComputedSource(source.id);
      if (mounted) await (widgetLoading = _loadWidgets());
      return true;
    } catch (_) {
      _error('Could not remove combined source.');
      return false;
    }
  }
}
