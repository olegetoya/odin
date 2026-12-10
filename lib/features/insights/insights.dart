import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../core/persistence/database.dart';
import '../reviews/review_facts.dart';
import '../tasks/task_dialogs.dart';
import '../today/dashboard.dart';
import '../today/dashboard_grid.dart';
import '../today/dashboard_layout.dart';
import '../trackers/tracker.dart';
import 'analytics_config.dart';
import 'analytics_panels.dart';
import 'analytics_widget.dart';
import 'analytics_widget_card.dart';
import 'analytics_widget_editor.dart';
import 'charts.dart';
import 'computed_source_editor.dart';
import 'pin_editor.dart';
import 'statistics.dart';
import 'widget_gallery.dart';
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
  List<WidgetPlacement>? draftPlacements;
  List<String> order = [];
  List<String>? draftOrder;
  bool hasLegacy = false;
  List<WidgetPlacement> placements = [];
  List<AnalyticsWidgetDefinition> definitions = [];
  final draftDefinitions = <AnalyticsWidgetDefinition>[];
  Iterable<AnalyticsWidgetDefinition> get allDefinitions => [
    ...definitions,
    ...draftDefinitions,
  ];
  StateSetter? refreshSource;
  NavigatorState? galleryNavigator;
  List<ChartPin> pins = [];
  List<ComputedSource> computed = [];
  late Future<void> widgetLoading = _loadWidgets();

  Future<void> _loadWidgets() async {
    final windows = OdinLayout.windows;
    final (
      storedPlacements,
      storedDefinitions,
      storedPins,
      storedComputed,
      storedOrder,
      legacy,
    ) = await (
      config.placements(windows),
      config.definitions(),
      config.pins(),
      config.computedSources(),
      config.overviewOrder(windows),
      config.hasLegacyOverview(),
    ).wait;
    if (!mounted) return;
    setState(() {
      placements = storedPlacements;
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
  String? trackerId, compareId;
  ChartKind? chartKind;
  int? rolling;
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
          draftOrder = _orderedIds(current, placements);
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
                              final previous = await config.layout();
                              if (!mounted || draft == null) return;
                              setState(() {
                                draft = previous;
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
      final columns = desktop
          ? 4
          : box.maxWidth >= 310 * scale
          ? 2
          : 1;
      final chart = _panel(defaults[4].panel, data);
      final habits = _panel(defaults[5].panel, data);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: OdinLayout.gap,
        children: [
          ..._metricRows([
            for (final tile in defaults.take(4)) _panel(tile.panel, data),
          ], columns),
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
            entries: (savedView) => savedView
                ? {'': _savedEntries()}
                : _templateEntries(current, data),
            createWidget: _editWidget,
            createGoal: () => _editWidget(view: WidgetView.goal),
            manageSources: _manageComputed,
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
      if (!_isShown(definition.id))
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
          added: false,
          add: () => _restoreWidget(definition),
          open: () => _editWidget(existing: definition),
        ),
  ];

  bool _isShown(String id) =>
      (draftPlacements ?? placements).any((p) => p.id == id && !p.hidden);

  Future<void> _restoreWidget(AnalyticsWidgetDefinition definition) async {
    final current = draftPlacements ?? placements;
    if (_isShown(definition.id)) return;
    final next = [
      for (final placement in current)
        if (placement.id == definition.id)
          placement.copyWith(hidden: false)
        else
          placement,
      if (!current.any((p) => p.id == definition.id))
        WidgetPlacement.forDefinition(definition),
    ];
    if (draftPlacements == null) {
      await config.savePlacements(OdinLayout.windows, next);
    }
    if (!mounted) return;
    setState(() {
      if (draftPlacements != null) {
        draftPlacements = next;
      } else {
        placements = next;
      }
    });
  }

  Map<String, List<GalleryEntry>> _templateEntries(
    List<AnalyticsTile> current,
    PeriodStatistics data,
  ) {
    final layout = draft ?? saved ?? current;
    final panels = <GalleryEntry>[
      for (final panel in AnalyticsPanel.values)
        if (panel != AnalyticsPanel.reports || _hasReports(data))
          (
            name: switch (panel) {
              AnalyticsPanel.board => 'Activity Board',
              AnalyticsPanel.trend => 'Task trend',
              AnalyticsPanel.completedTrend => 'Completed tasks (trend)',
              _ => panel.label,
            },
            description: switch (panel) {
              AnalyticsPanel.metrics =>
                'Task, habit and daily performance statistics',
              AnalyticsPanel.board => 'Daily activity and recorded values',
              AnalyticsPanel.trend => 'Task completion over time',
              AnalyticsPanel.goals => 'Weekly habit goals and completion',
              AnalyticsPanel.observations => 'Patterns in recorded activity',
              AnalyticsPanel.completion =>
                'Percentage of planned tasks completed',
              AnalyticsPanel.completed => 'Number of tasks completed',
              AnalyticsPanel.adherence => 'Daily marks and weekly habit goals',
              AnalyticsPanel.perfect => 'Number of perfect days',
              AnalyticsPanel.completedTrend => 'Completed tasks over time',
              AnalyticsPanel.performance => 'Performance by habit',
              AnalyticsPanel.coverage => 'Days with recorded data',
              AnalyticsPanel.reports => 'Consistency of completed reports',
            },
            icon: panel == AnalyticsPanel.board
                ? Icons.grid_on
                : panel == AnalyticsPanel.trend ||
                      panel == AnalyticsPanel.completedTrend
                ? Icons.bar_chart
                : Icons.analytics_outlined,
            value: switch (panel) {
              AnalyticsPanel.completion => percent(data.completion),
              AnalyticsPanel.completed => '${data.tasks.completed}',
              AnalyticsPanel.adherence => percent(data.adherence),
              AnalyticsPanel.perfect => '${data.perfect}',
              AnalyticsPanel.reports => percent(data.reportCoverage),
              _ => null,
            },
            added: layout.any((tile) => tile.panel == panel),
            add: () => _addPanel(layout, panel),
            open: null,
          ),
    ];
    return {
      'Tasks & habits': [
        for (final panel in [
          AnalyticsPanel.completion,
          AnalyticsPanel.completedTrend,
          AnalyticsPanel.board,
          AnalyticsPanel.performance,
        ])
          panels[panel.index],
        _sourceDetails(
          'Tasks',
          'Task statistics and history',
          Icons.task_alt,
          'tasks',
        ),
        _sourceDetails(
          'Habits',
          'Habit statistics and goals',
          Icons.check_circle_outline,
          'habits',
        ),
        _sourceDetails(
          'Daily performance',
          'Perfect days, reports and activity history',
          Icons.today,
          'daily',
        ),
      ],
      'Your trackers': [
        for (final tracker in trackers.where((item) => item.archived == null))
          ..._sourceTemplates(WidgetSource.tracker(tracker)),
      ],
      'Combined sources': [
        for (final item in computed)
          if (resolveWidgetSource(stats, item.sourceId, computed)
              case final source?)
            ..._sourceTemplates(source)
          else
            _sourceDetails(
              item.title,
              'Source trackers unavailable',
              Icons.functions,
              item.sourceId,
            ),
      ],
      'Archived trackers': [
        for (final tracker in trackers.where((item) => item.archived != null))
          ..._sourceTemplates(WidgetSource.tracker(tracker)),
      ],
      'Reports & more': [
        for (final panel in [
          AnalyticsPanel.metrics,
          AnalyticsPanel.completed,
          AnalyticsPanel.adherence,
          AnalyticsPanel.goals,
          AnalyticsPanel.trend,
          AnalyticsPanel.perfect,
          AnalyticsPanel.coverage,
          AnalyticsPanel.observations,
        ])
          panels[panel.index],
        if (_hasReports(data)) panels.last,
      ],
    };
  }

  GalleryEntry _sourceDetails(
    String name,
    String description,
    IconData icon,
    String id,
  ) => (
    name: name,
    description: description,
    icon: icon,
    value: null,
    added: false,
    add: null,
    open: () => _browseSource(id, name),
  );

  Iterable<GalleryEntry> _sourceTemplates(WidgetSource source) sync* {
    final kind = source.tracker?.kind;
    final measure = switch (kind) {
      TrackerKind.duration ||
      TrackerKind.counter ||
      null => WidgetMeasure.total,
      TrackerKind.daily ||
      TrackerKind.weekly ||
      TrackerKind.boolean => WidgetMeasure.rate,
      TrackerKind.limit => WidgetMeasure.limitRate,
      TrackerKind.text => WidgetMeasure.count,
      _ => WidgetMeasure.average,
    };
    final view = kind == TrackerKind.text
        ? WidgetView.journal
        : WidgetView.metric;
    final description = switch (kind) {
      TrackerKind.duration => 'Total recorded duration',
      TrackerKind.time => 'Average recorded time',
      TrackerKind.weekly => 'Share of weekly goals met',
      TrackerKind.daily || TrackerKind.boolean => 'Completion rate',
      TrackerKind.limit => 'Share of records within the limit',
      TrackerKind.text => 'Read recorded entries',
      TrackerKind.counter => 'Total recorded count',
      null => 'Total across matched dates',
      _ => 'Average of recorded values',
    };
    if (source.views.contains(view) &&
        source.measures(view).contains(measure)) {
      yield _preset(
        source,
        view,
        measure,
        view == WidgetView.journal
            ? 'Journal'
            : kind == TrackerKind.weekly
            ? 'Weekly goals met'
            : measure.label,
        description,
      );
    }
    if (kind == TrackerKind.duration || source.computed != null) {
      yield _preset(
        source,
        WidgetView.bar,
        WidgetMeasure.total,
        'Trend',
        'Recorded totals over time',
      );
    }
    if (kind == TrackerKind.numeric || kind == TrackerKind.time) {
      yield _preset(
        source,
        WidgetView.metric,
        WidgetMeasure.latest,
        'Latest',
        'Latest recorded value',
      );
    }
  }

  GalleryEntry _preset(
    WidgetSource source,
    WidgetView view,
    WidgetMeasure measure,
    String label,
    String description,
  ) {
    final name = '${source.title} · $label';
    final matching = allDefinitions
        .where(
          (item) =>
              item.sourceId == source.id &&
              item.view == view &&
              item.measure == measure &&
              item.period == null &&
              item.grouping == WidgetGrouping.auto &&
              item.compareTrackerId == null &&
              item.rolling == null &&
              !item.showLimit &&
              !item.metricComparison,
        )
        .toList();
    final restored = matching.firstOrNull;
    return (
      name: name,
      description: source.tracker?.archived == null
          ? description
          : '$description · Archived',
      icon: _galleryIcon(view),
      value: null,
      added: matching.any((item) => _isShown(item.id)),
      add: () async {
        if (restored != null) {
          await _restoreWidget(restored);
          return;
        }
        final definition = AnalyticsWidgetDefinition(
          sourceId: source.id,
          view: view,
          measure: measure,
          title: name,
        );
        if (draftPlacements != null) {
          setState(() {
            draftDefinitions.add(definition);
            draftPlacements!.add(WidgetPlacement.forDefinition(definition));
          });
        } else {
          await config.saveWidget(
            definition,
            placeOnWindows: OdinLayout.windows,
          );
          if (mounted) await (widgetLoading = _loadWidgets());
        }
      },
      open: () => _browseSource(source.id, source.title),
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

  Future<void> _addPanel(
    List<AnalyticsTile> layout,
    AnalyticsPanel panel,
  ) async {
    final next = [...layout, (panel: panel, width: PanelWidth.single)];
    if (draft == null) await config.saveOverview(OdinLayout.windows, next);
    if (!mounted) return;
    setState(() {
      if (draft != null) {
        draft = next;
      } else {
        saved = next;
      }
    });
  }

  Future<ComputedSource?> _createCombined() => _saveCombined();

  Future<void> _manageComputed([ComputedSource? existing]) async {
    await _saveCombined(existing);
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
      createCombined: _createCombined,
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
    if (draftIndex >= 0 && pin == null) {
      setState(() => draftDefinitions[draftIndex] = definition);
      return;
    }
    await _writeWidgets(() async {
      final place = existing == null && !directPin;
      await config.saveWidget(
        definition,
        placeOnWindows: place && draftPlacements == null
            ? OdinLayout.windows
            : null,
        pin: pin,
      );
      if (draftIndex >= 0) draftDefinitions.removeAt(draftIndex);
      if (place && draftPlacements != null) {
        draftPlacements!.add(WidgetPlacement.forDefinition(definition));
      }
    });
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
    draftOrder = current;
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
                setState(() => draft!.removeAt(index));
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
    final nextPlacements = draftPlacements;
    final nextOrder = draftOrder == null
        ? null
        : _orderedIds(layout, nextPlacements!);
    setState(() => saving = true);
    try {
      await config.db.transaction(() async {
        await config.saveOverview(OdinLayout.windows, layout);
        if (nextPlacements case final next?) {
          for (final definition in draftDefinitions) {
            if (next.any((placement) => placement.id == definition.id)) {
              await config.putDefinition(definition);
            }
          }
          await config.savePlacements(OdinLayout.windows, next);
          await config.saveOverviewOrder(OdinLayout.windows, nextOrder ?? []);
        }
      });
      if (mounted) {
        setState(() {
          saved = layout;
          if (nextPlacements != null) {
            definitions = [
              ...definitions,
              ...draftDefinitions.where(
                (item) =>
                    nextPlacements.any((placement) => placement.id == item.id),
              ),
            ];
          }
          draftDefinitions.clear();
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
    AnalyticsPanel.completed => _completedMetric(data),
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
    AnalyticsPanel.coverage => MetricCard(
      'Data coverage',
      '${data.covered} / ${data.days}',
      detail: 'Days with recorded facts',
    ),
    AnalyticsPanel.reports =>
      _hasReports(data)
          ? MetricCard(
              'Report consistency',
              percent(data.reportCoverage),
              detail:
                  '${data.requiredReports} / ${data.expectedReports} scheduled reports',
            )
          : const SizedBox.shrink(),
    AnalyticsPanel.metrics => _metrics(data),
    AnalyticsPanel.board => _board(data),
    AnalyticsPanel.trend => Panel(
      'Task trend',
      taskTrend(context, stats, span, ChartKind.bar),
      titleAction: _pinAction(),
    ),
    AnalyticsPanel.goals => _goals(data),
    AnalyticsPanel.observations => _observations(data),
  };

  bool _hasReports(PeriodStatistics data) =>
      data.expectedReports > 0 || data.reports > 0;

  Widget _completedMetric(PeriodStatistics data) {
    final comparison = period.comparison(span, stats.today);
    String? detail;
    if (comparison != null && !comparison.previous.end.isBefore(stats.first)) {
      final previous = stats.taskCounts(comparison.previous);
      final current = stats.taskCounts(comparison.current);
      final delta = current.completed - previous.completed;
      detail = '${delta > 0 ? '+' : ''}$delta vs previous period';
      if (comparison.current != stats.elapsed(span)) {
        detail +=
            '\n${spanLabel(context, comparison.current)} vs ${spanLabel(context, comparison.previous)}';
      }
    }
    return MetricCard(
      'Completed tasks',
      '${data.tasks.completed}',
      detail: detail,
      compact: true,
    );
  }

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
          setState(
            () => draft = current.where((tile) => tile.panel != panel).toList(),
          );
          await _saveLayout();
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

  Widget _metrics(
    PeriodStatistics data, {
    bool tasksOnly = false,
  }) => DashboardGrid([
    (
      id: const ValueKey('task-metric'),
      width: PanelWidth.single,
      child: MetricCard(
        'Task completion',
        percent(data.completion),
        detail: '${data.tasks.completed} / ${data.tasks.planned} tasks',
        titleAction: _pinMetric(PinMetric.tasks),
      ),
    ),
    if (!tasksOnly)
      (
        id: const ValueKey('habit-metric'),
        width: PanelWidth.single,
        child: MetricCard(
          'Habit adherence',
          percent(data.adherence),
          titleAction: _pinMetric(PinMetric.habits),
          detail:
              '${data.dailyDone} / ${data.dailyDue} daily marks · ${data.weeklyMet} / ${data.weeklyDue} weekly goals',
        ),
      ),
    (
      id: const ValueKey('perfect-metric'),
      width: PanelWidth.single,
      child: MetricCard(
        'Perfect days',
        '${data.perfect}',
        titleAction: _pinMetric(PinMetric.perfect),
        detail:
            '${percent(fraction(data.perfect, data.plannedDays))} of ${data.plannedDays} planned days',
      ),
    ),
    (
      id: const ValueKey('coverage-metric'),
      width: PanelWidth.single,
      child: MetricCard(
        'Data coverage',
        '${data.covered} / ${data.days}',
        detail: 'Days with recorded facts',
      ),
    ),
    if (!tasksOnly && (data.expectedReports > 0 || data.reports > 0))
      (
        id: const ValueKey('report-metric'),
        width: PanelWidth.single,
        child: MetricCard(
          'Report consistency',
          percent(data.reportCoverage),
          titleAction: _pinMetric(PinMetric.reports),
          detail:
              '${data.requiredReports} / ${data.expectedReports} scheduled reports · ${data.reports} recorded',
        ),
      ),
  ], metrics: true);

  Widget _pinMetric(PinMetric metric) => IconButton(
    tooltip: 'Pin ${metric.label}',
    icon: const Icon(Icons.push_pin_outlined, size: 18),
    onPressed: () => pinChart(
      context,
      config,
      trackers,
      null,
      period,
      ChartKind.bar,
      span,
      initialMetric: metric,
      metricOnly: true,
    ),
  );

  Widget _board(PeriodStatistics data, {ValueChanged<DateTime>? openDay}) {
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
          onChanged: (item) =>
              (refreshSource ?? setState)(() => metric = item!),
        ),
        if (selected == _Heat.tracker) _trackerPicker(),
        Text(
          'Selected · ${spanLabel(context, boardSpan)}',
          style: const TextStyle(color: secondary),
        ),
        PagedActivityBoard(
          stats,
          boardSpan,
          openDay ?? widget.openDay,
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

  Widget _goals(PeriodStatistics data) => Panel(
    'Habit progress',
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text('${data.weeklyMet} / ${data.weeklyDue} eligible goals met'),
        for (final item in trackers.where((t) => t.kind.habit))
          if (stats.tracker(item, span) case final habit
              when habit.eligible > 0)
            if (habit.weeks.lastOrNull case final week?)
              Text(
                '${item.title} · ${week.count} / ${week.target}${week.frozen ? ' · Frozen' : ''}',
              )
            else
              Text(
                '${item.title} · ${habit.positive} / ${habit.eligible} days',
              ),
      ],
    ),
  );

  Widget _observations(PeriodStatistics data) {
    final comparison = period.comparison(span, stats.today);
    final items = <String>[];
    if (comparison != null) {
      final current = stats.totals(comparison.current);
      final previous = stats.totals(comparison.previous);
      if (current.tasks.planned >= 4 && previous.tasks.planned >= 4) {
        final change = ((current.completion! - previous.completion!) * 100)
            .round();
        if (change != 0) {
          items.add(
            'Task completion ${change > 0 ? 'rose' : 'fell'} by ${change.abs()} percentage points.',
          );
        }
      }
      if (current.dailyDue >= 4 && previous.dailyDue >= 4) {
        final change =
            ((fraction(current.dailyDone, current.dailyDue)! -
                        fraction(previous.dailyDone, previous.dailyDue)!) *
                    100)
                .round();
        if (change != 0) {
          items.add(
            'Daily habit adherence ${change > 0 ? 'rose' : 'fell'} by ${change.abs()} percentage points.',
          );
        }
      }
    }
    if (data.tasks.planned >= 6 &&
        data.tasks.planned - data.tasks.completed >= 3) {
      items.add(
        '${data.tasks.planned - data.tasks.completed} of ${data.tasks.planned} planned tasks remain incomplete for this period.',
      );
    }
    final sample = [
      for (final (index, value) in data.weekdays.indexed)
        if (value.planned >= 3)
          (index: index, rate: value.completed / value.planned),
    ]..sort((a, b) => b.rate.compareTo(a.rate));
    if (sample.length >= 2 && sample[0].rate > sample[1].rate) {
      const names = [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ];
      items.add(
        '${names[sample.first.index]} had the highest completion at ${percent(sample.first.rate)}.',
      );
    }
    return Panel(
      'Observations',
      items.isEmpty
          ? const Text('More recorded data is needed for an observation.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: items.map(Text.new).toList(),
            ),
    );
  }

  Widget _tasks(PeriodStatistics data) {
    final comparison = period.comparison(span, stats.today);
    final current = comparison == null
        ? null
        : stats.totals(comparison.current).completion;
    final previous = comparison == null
        ? null
        : stats.totals(comparison.previous).completion;
    return Column(
      spacing: OdinLayout.gap,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _metrics(data, tasksOnly: true),
        Panel(
          'Task counts',
          Wrap(
            spacing: 18,
            runSpacing: 7,
            children: [
              Text('Planned ${data.tasks.planned}'),
              Text('Completed ${data.tasks.completed}'),
              Text('Incomplete ${data.tasks.planned - data.tasks.completed}'),
              Text(
                'Daily load ${data.days == 0 ? 'N/A' : shortNumber(data.tasks.planned / data.days)}',
              ),
            ],
          ),
        ),
        if (comparison != null)
          Panel(
            'Previous period',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(
                  '${spanLabel(context, comparison.current)} · ${percent(current)}',
                ),
                Text(
                  '${spanLabel(context, comparison.previous)} · ${percent(previous)}',
                ),
                if (current != null && previous != null)
                  Text(
                    '${shortNumber((current - previous) * 100)} percentage points',
                  ),
              ],
            ),
          ),
        Panel(
          'Completed tasks',
          taskTrend(context, stats, span, ChartKind.bar),
        ),
      ],
    );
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
    onChanged: (id) => (refreshSource ?? setState)(() {
      trackerId = id;
      chartKind = null;
      compareId = null;
      rolling = null;
    }),
  );

  Future<void> _browseSource(String id, String label) async {
    final previous = (trackerId, chartKind, rolling, compareId, metric);
    trackerId = id.startsWith('tracker:') ? id.substring(8) : null;
    chartKind = null;
    rolling = null;
    compareId = null;
    final editorSource = switch (id) {
      'tasks' => GeneralSource.tasks.id,
      'habits' => GeneralSource.habitRate.id,
      'daily' => GeneralSource.perfect.id,
      _ => id,
    };
    try {
      final date = await showDialog<DateTime>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) {
            refreshSource = update;
            final data = stats.totals(span);
            final combined = computed
                .where((item) => item.sourceId == id)
                .firstOrNull;
            return AnalyticsDialog(
              title: label,
              width: OdinLayout.readingWidth,
              fullscreen: !OdinLayout.windows,
              content: Column(
                spacing: OdinLayout.gap,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(spanLabel(context, span)),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () => _editWidget(
                          sourceId: editorSource,
                          chart: chartKind,
                        ),
                        child: const Text('Create widget'),
                      ),
                      TextButton(
                        onPressed: () => _editWidget(
                          sourceId: editorSource,
                          chart: chartKind,
                          directPin: true,
                        ),
                        child: const Text('Pin to Today'),
                      ),
                      if (combined != null) ...[
                        TextButton(
                          onPressed: () async {
                            await _manageComputed(combined);
                            if (context.mounted) update(() {});
                          },
                          child: const Text('Edit combined source'),
                        ),
                        TextButton(
                          onPressed: () => _removeCombined(context, combined),
                          child: const Text('Remove combined source'),
                        ),
                      ],
                    ],
                  ),
                  switch (id) {
                    'tasks' => _tasks(data),
                    'habits' => Column(
                      spacing: OdinLayout.gap,
                      children: [
                        _panel(AnalyticsPanel.adherence, data),
                        _performance(showMenu: false),
                        _goals(data),
                      ],
                    ),
                    'daily' => Column(
                      spacing: OdinLayout.gap,
                      children: [
                        _panel(AnalyticsPanel.perfect, data),
                        _panel(AnalyticsPanel.coverage, data),
                        if (_hasReports(data))
                          _panel(AnalyticsPanel.reports, data),
                        _board(
                          data,
                          openDay: (date) => Navigator.pop(context, date),
                        ),
                        _observations(data),
                      ],
                    ),
                    _ when combined != null => _computedDetail(id),
                    _ => _trackers(
                      openDay: (date) => Navigator.pop(context, date),
                    ),
                  },
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        ),
      );
      if (date != null && mounted) {
        galleryNavigator?.pop();
        widget.openDay(date);
      }
    } finally {
      refreshSource = null;
      if (mounted) {
        setState(() {
          trackerId = previous.$1;
          chartKind = previous.$2;
          rolling = previous.$3;
          compareId = previous.$4;
          metric = previous.$5;
        });
      }
    }
  }

  Future<void> _removeCombined(
    BuildContext dialogContext,
    ComputedSource source,
  ) async {
    final confirmed = await showDialog<bool>(
      context: dialogContext,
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
    if (confirmed != true || !mounted) return;
    await config.removeComputedSource(source.id);
    if (mounted) await (widgetLoading = _loadWidgets());
    if (dialogContext.mounted) Navigator.pop(dialogContext);
  }

  Widget _computedDetail(String id) {
    final definition = computed
        .where((item) => item.sourceId == id)
        .firstOrNull;
    final operands = definition?.operands(stats);
    if (definition == null || operands == null) {
      return const Text('One or more source trackers are unavailable.');
    }
    final (left, right) = operands;
    final count = definition.series(stats, span).length;
    return Column(
      spacing: OdinLayout.gap,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('${definition.operation.label} · ${left.title}, ${right.title}'),
        Text(
          '$count / ${calendarDays(stats.elapsed(span))} days with both values',
        ),
        AnalyticsWidgetCard(
          AnalyticsWidgetDefinition(
            id: 'preview',
            sourceId: id,
            view: WidgetView.line,
            measure: WidgetMeasure.total,
          ),
          stats,
          span,
          period,
          computed: computed,
        ),
      ],
    );
  }

  Widget _trackers({ValueChanged<DateTime>? openDay}) {
    final item = tracker;
    if (item == null) {
      return const Panel('Trackers', Text('No trackers available.'));
    }
    final allowed = trackerCharts(item);
    final selected = allowed.contains(chartKind)
        ? chartKind!
        : allowed.firstOrNull;
    final compatible = trackers
        .where(
          (t) => t.id != item.id && t.kind == item.kind && t.unit == item.unit,
        )
        .toList();
    final rollingAvailable =
        item.kind == TrackerKind.numeric ||
        item.kind == TrackerKind.rating ||
        item.kind == TrackerKind.counter ||
        item.kind == TrackerKind.duration ||
        item.kind == TrackerKind.limit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: OdinLayout.gap,
      children: [
        _trackerMetrics(item),
        if (selected != null)
          Panel(
            'Tracker chart',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Wrap(
                  spacing: 7,
                  runSpacing: 4,
                  children: [
                    for (final kind in allowed)
                      ChoiceChip(
                        label: Text(kind.label),
                        selected: kind == selected,
                        onSelected: (_) =>
                            (refreshSource ?? setState)(() => chartKind = kind),
                      ),
                  ],
                ),
                if (rollingAvailable && selected == ChartKind.line)
                  Wrap(
                    spacing: 7,
                    runSpacing: 4,
                    children: [
                      for (final days in [7, 30, 90])
                        FilterChip(
                          label: Text('$days-day average'),
                          selected: rolling == days,
                          onSelected: (checked) => (refreshSource ?? setState)(
                            () => rolling = checked ? days : null,
                          ),
                        ),
                    ],
                  ),
                if (rollingAvailable &&
                    compatible.isNotEmpty &&
                    selected != ChartKind.histogram)
                  DropdownButtonFormField<String>(
                    key: ValueKey(compareId),
                    initialValue: compareId ?? '',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Add another series',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('One series'),
                      ),
                      for (final t in compatible)
                        DropdownMenuItem(
                          value: t.id,
                          child: Text(t.title, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (value) =>
                        (refreshSource ?? setState)(() => compareId = value),
                  ),
                trackerChart(
                  context,
                  stats,
                  item,
                  span,
                  selected,
                  compare: compatible
                      .where((t) => t.id == compareId)
                      .firstOrNull,
                  movingDays: selected == ChartKind.line ? rolling : null,
                ),
              ],
            ),
            titleAction: item.kind == TrackerKind.weekly
                ? _pinAction(item, selected)
                : null,
          ),
        TrackerDetails(stats, item, span, key: ValueKey((item.id, span))),
        AnalyticsWidgetCard(
          AnalyticsWidgetDefinition(
            id: 'history-preview',
            sourceId: WidgetSource.tracker(item).id,
            view: item.kind == TrackerKind.text
                ? WidgetView.journal
                : WidgetView.history,
            measure: WidgetSource.tracker(item)
                .measures(WidgetView.history)
                .first,
          ),
          stats,
          span,
          period,
          openDay: openDay,
        ),
      ],
    );
  }

  Widget _trackerMetrics(Tracker item) {
    final source = WidgetSource.tracker(item);
    final measures = switch (item.kind) {
      TrackerKind.counter || TrackerKind.duration => [
        WidgetMeasure.total,
        WidgetMeasure.average,
        WidgetMeasure.maximum,
      ],
      TrackerKind.numeric || TrackerKind.rating => [
        WidgetMeasure.latest,
        WidgetMeasure.average,
        WidgetMeasure.maximum,
      ],
      TrackerKind.limit => [WidgetMeasure.limitRate, WidgetMeasure.violations],
      TrackerKind.daily || TrackerKind.weekly => [
        WidgetMeasure.rate,
        WidgetMeasure.currentStreak,
        WidgetMeasure.bestStreak,
      ],
      TrackerKind.boolean => [WidgetMeasure.rate, WidgetMeasure.positive],
      TrackerKind.time => [WidgetMeasure.latest, WidgetMeasure.average],
      TrackerKind.text => [WidgetMeasure.count],
    };
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final columns = box.maxWidth >= 630 * scale && measures.length >= 3
            ? 3
            : box.maxWidth >= 310 * scale && measures.length >= 2
            ? 2
            : 1;
        return Column(
          spacing: OdinLayout.gap,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _metricRows([
            for (final measure in measures)
              MetricCard(
                measure.label,
                _trackerValue(source, measure),
                compact: true,
              ),
          ], columns).toList(),
        );
      },
    );
  }

  String _trackerValue(WidgetSource source, WidgetMeasure measure) {
    final value = source.value(stats, span, measure);
    if (value == null) return 'N/A';
    if (source.tracker?.kind == TrackerKind.time) {
      return timeOfDay(value.round() % 1440).format(context);
    }
    final unit = source.unit(measure);
    return '${shortNumber(value)}${unit == '%' || unit.isEmpty ? unit : ' $unit'}';
  }

  Widget _pinAction([Tracker? tracker, ChartKind? chart]) => IconButton(
    tooltip: 'Pin to dashboard',
    icon: const Icon(Icons.push_pin_outlined, size: 19),
    onPressed: () => pinChart(
      context,
      config,
      trackers,
      tracker,
      period,
      chart ?? ChartKind.bar,
      span,
    ),
  );
}
