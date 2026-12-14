import 'dart:async';

import 'package:drift/drift.dart' show TableUpdate, TableUpdateQuery;

import '../../app/adaptive_card_layout.dart';
import '../../app/layout_card_actions.dart';

import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../today/dashboard.dart';
import '../trackers/tracker.dart';
import 'analytics_config.dart';
import '../goals/goal_repository.dart';
import 'analytics_panels.dart';
import 'analytics_widget.dart';
import 'analytics_widget_card.dart';
import 'analytics_widget_editor.dart';
import 'charts.dart';
import 'statistics.dart';
import 'widget_presets.dart';
import 'widget_heatmap.dart';

Future<void> pinChart(
  BuildContext context,
  AnalyticsConfig config,
  List<Tracker> trackers,
  Tracker? initialTracker,
  StatsPeriod initialPeriod,
  ChartKind initialChart,
  DateSpan initialRange, {
  PinMetric initialMetric = PinMetric.tasks,
  bool metricOnly = false,
}) async {
  var selected = initialTracker;
  var period = initialPeriod == StatsPeriod.custom
      ? StatsPeriod.last30
      : initialPeriod;
  var chart = initialChart;
  var asMetric = metricOnly;
  var metric = initialMetric;
  final pin = await showDialog<ChartPin>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (context, update) {
        final choices = selected == null
            ? metric == PinMetric.tasks
                  ? ChartKind.values
                  : const <ChartKind>[]
            : trackerCharts(selected!);
        final effectiveChart = choices.contains(chart)
            ? chart
            : choices.firstOrNull;
        final format = asMetric || effectiveChart == null
            ? 'metric'
            : effectiveChart.name;
        return AlertDialog(
          title: const Text('Pin to dashboard'),
          scrollable: true,
          content: SizedBox(
            width: 350,
            child: Column(
              spacing: 12,
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selected?.id ?? 'metric:${metric.name}',
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Data'),
                  items: [
                    for (final kind in PinMetric.values)
                      if (kind != PinMetric.reports || kind == initialMetric)
                        DropdownMenuItem(
                          value: 'metric:${kind.name}',
                          child: Text(kind.label),
                        ),
                    for (final item in trackers)
                      DropdownMenuItem(
                        value: item.id,
                        child: Text(
                          item.title,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (id) => update(() {
                    selected = trackers.where((t) => t.id == id).firstOrNull;
                    if (id?.startsWith('metric:') == true) {
                      metric = PinMetric.values.byName(id!.substring(7));
                      asMetric = metric != PinMetric.tasks;
                    }
                  }),
                ),
                DropdownButtonFormField<String>(
                  key: ValueKey((selected?.id, format)),
                  isExpanded: true,
                  initialValue: format,
                  decoration: const InputDecoration(labelText: 'Display'),
                  items: [
                    const DropdownMenuItem(
                      value: 'metric',
                      child: Text('Metric card'),
                    ),
                    for (final choice in choices)
                      DropdownMenuItem(
                        value: choice.name,
                        child: Text(choice.label),
                      ),
                  ],
                  onChanged: (value) => update(() {
                    asMetric = value == 'metric';
                    if (!asMetric) chart = ChartKind.values.byName(value!);
                  }),
                ),
                DropdownButtonFormField<StatsPeriod>(
                  initialValue: period,
                  decoration: const InputDecoration(labelText: 'Period'),
                  items: [
                    for (final value in StatsPeriod.standard)
                      DropdownMenuItem(value: value, child: Text(value.label)),
                  ],
                  onChanged: (value) => update(() => period = value!),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                ChartPin(
                  trackerId: selected?.id,
                  period: period,
                  chart: effectiveChart ?? ChartKind.bar,
                  asMetric: format == 'metric',
                  metric: metric,
                ),
              ),
              child: const Text('Pin to Today'),
            ),
          ],
        );
      },
    ),
  );
  if (pin == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await config.addPin(pin);
  } catch (_) {
    if (messenger.mounted) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not pin chart.')),
      );
    }
  }
}

class PinnedStatistics extends StatefulWidget {
  const PinnedStatistics(
    this.statistics,
    this.config, {
    required this.now,
    required this.editing,
    required this.openDay,
    this.openTrackerDay,
    this.draft,
    this.cards = const [],
    this.order = const [],
    this.onReorder,
    this.onUnpin,
    this.onResize,
    this.onEnter,
    this.enabled = true,
    super.key,
  });
  final Statistics statistics;
  final DateTime now;
  final AnalyticsConfig config;
  final bool editing;
  final List<ChartPin>? draft;
  final List<LayoutCard> cards;
  final List<String> order;
  final ValueChanged<List<LayoutCardId>>? onReorder;
  final ValueChanged<ChartPin>? onUnpin;
  final void Function(LayoutCardId, PanelWidth)? onResize;
  final VoidCallback? onEnter;
  final bool enabled;
  final ValueChanged<DateTime> openDay;
  final ValueChanged<DateTime>? openTrackerDay;

  @override
  PinnedStatisticsState createState() => PinnedStatisticsState();
}

class PinnedStatisticsState extends State<PinnedStatistics> {
  late Future<
    ({List<ChartPin> pins, List<AnalyticsWidgetDefinition> definitions})
  >
  loading = _load();

  List<ChartPin>? readyPins;

  Future<List<ChartPin>> prepare() async {
    while (true) {
      final current = loading;
      final data = await current;
      if (current == loading) return data.pins.where(_onPlatform).toList();
    }
  }

  Future<({List<ChartPin> pins, List<AnalyticsWidgetDefinition> definitions})>
  _load() async => (
    pins: await widget.config.pins(),
    definitions: await widget.config.todayDefinitions(),
  );

  late final StreamSubscription<Set<TableUpdate>> _changes;

  @override
  void initState() {
    super.initState();
    _changes = widget.config.db
        .tableUpdates(
          const TableUpdateQuery.allOf([
            TableUpdateQuery.onTableName(GoalRepository.table),
            TableUpdateQuery.onTableName(AnalyticsConfig.pinMetadata),
          ]),
        )
        .listen((_) => _refreshGoals());
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    super.dispose();
  }

  void _refreshGoals() {
    if (mounted) {
      setState(() {
        readyPins = null;
        loading = _load();
      });
    }
  }

  bool _onPlatform(ChartPin pin) =>
      pin.platform == null ||
      pin.platform == AnalyticsConfig.platformName(OdinLayout.windows);

  bool busy = false;

  @override
  void didUpdateWidget(PinnedStatistics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editing && !widget.editing) {
      readyPins = null;
      loading = _load();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: loading,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () => setState(() {
            readyPins = null;
            loading = _load();
          }),
          child: const Text('Could not load pinned widgets. Retry'),
        );
      }
      final stored =
          snapshot.data?.pins.where(_onPlatform).toList() ?? const <ChartPin>[];
      if (snapshot.connectionState == ConnectionState.done) readyPins = stored;
      final pins = widget.draft ?? stored;
      final definitions =
          snapshot.data?.definitions ?? const <AnalyticsWidgetDefinition>[];
      final cards = {
        for (final card in widget.cards) layoutId(card.id): card,
        for (final pin in pins)
          'pin:${pin.id}': LayoutCard(
            id: (kind: CardKind.pin, value: pin.id),
            title: _definition(pin, definitions)?.isTaskCompletionBoard == true
                ? taskCompletionBoardTitle
                : _definition(pin, definitions)?.displayTitle(
                        resolveWidgetSource(
                          widget.statistics,
                          _definition(pin, definitions)!.sourceId,
                        ),
                      ) ??
                      pin.metric.label,
            family: _definition(pin, definitions)?.isTaskCompletionBoard == true
                ? CardFamily.chart
                : _definition(pin, definitions)?.view.layoutFamily ??
                      (pin.asMetric ? CardFamily.metric : CardFamily.chart),
            minimumWidth: _definition(pin, definitions)?.measure.streak == true
                ? 245
                : 0,
            width: pin.width,
            child: _card(context, pin, definitions, _actions(pin, definitions)),
            action: layoutRemove(
              'Unpin',
              () => widget.onUnpin?.call(pin),
              icon: Icons.push_pin_outlined,
            ),
          ),
      };
      final ids = {
        for (final pin in pins)
          if (!widget.order.contains('pin:${pin.id}')) 'pin:${pin.id}',
        ...widget.order,
        for (final card in widget.cards)
          if (!widget.order.contains(layoutId(card.id))) layoutId(card.id),
      };
      return AdaptiveCardLayout(
        [for (final id in ids) ?cards[id]],
        editing: widget.editing,
        enter: readyPins == null ? null : widget.onEnter,
        enabled: widget.enabled,
        reorder: widget.onReorder,
        resize: widget.onResize,
      );
    },
  );

  AnalyticsWidgetDefinition? _definition(
    ChartPin pin,
    List<AnalyticsWidgetDefinition> definitions,
  ) => definitions.where((item) => item.id == pin.definitionId).firstOrNull;

  Widget _card(
    BuildContext context,
    ChartPin pin,
    List<AnalyticsWidgetDefinition> definitions,
    Widget? actions,
  ) {
    final stats = widget.statistics;
    final tracker = stats.facts.trackers.trackers
        .where((t) => t.id == pin.trackerId)
        .firstOrNull;
    final span = pin.period.span(
      stats.today,
      stats.first,
      stats.today,
      pin.range,
    );
    if (pin.definitionId != null) {
      final definition = _definition(pin, definitions);
      if (definition == null) {
        return Panel(
          'Widget unavailable',
          const Text('Use Customize dashboard to unpin this widget.'),
          titleAction: actions,
        );
      }
      return AnalyticsWidgetCard(
        definition,
        stats,
        pin.resolve(definition, stats),
        pin.effectivePeriod(definition),
        placementPeriod: pin.period,
        placementRange: pin.range,
        actions: actions,
        openDay: widget.openDay,
        openTrackerDay: widget.openTrackerDay,
      );
    }
    final title =
        tracker?.title ??
        (pin.trackerId == null ? pin.metric.label : 'Tracker unavailable');
    Widget? child;
    if (pin.metric == PinMetric.reports && pin.trackerId == null) {
      final data = stats.totals(span);
      if (data.expectedReports == 0 && data.reports == 0) {
        return const SizedBox.shrink();
      }
    }
    if (pin.unavailableChart != null) {
      child = const Text(
        'This chart is unavailable. You can unpin it in Customize dashboard.',
      );
    } else if (pin.trackerId != null && tracker == null) {
      child = const Text('This tracker is unavailable.');
    } else if (pin.asMetric) {
      if (tracker == null) {
        final data = stats.totals(span);
        final value = switch (pin.metric) {
          PinMetric.tasks =>
            '${percent(data.completion)} · ${data.tasks.completed} / ${data.tasks.planned} tasks',
          PinMetric.habits => percent(data.adherence),
          PinMetric.perfect =>
            '${data.perfect} / ${data.plannedDays} planned days',
          PinMetric.reports => percent(data.reportCoverage),
        };
        child = Text(value, style: Theme.of(context).textTheme.titleLarge);
      } else {
        final data = stats.tracker(tracker, span);
        final metric = switch (tracker.kind) {
          TrackerKind.weekly =>
            '${data.weeks.where((w) => w.eligible && w.count >= w.target).length} goals met',
          TrackerKind.daily => percent(fraction(data.positive, data.eligible)),
          TrackerKind.time || _ =>
            data.average == null
                ? 'N/A'
                : '${shortNumber(data.average!)} ${tracker.unit.label}',
        };
        child = Text(metric, style: Theme.of(context).textTheme.titleLarge);
      }
    } else {
      child = tracker == null
          ? taskTrend(context, stats, span, pin.chart)
          : trackerChart(context, stats, tracker, span, pin.chart);
    }
    return Panel(
      title,
      child,
      detail: pin.period == StatsPeriod.custom
          ? spanLabel(context, span)
          : pin.period.label,
      titleAction: actions,
    );
  }

  Future<void> _editLegacyPin(ChartPin pin) async {
    final stats = widget.statistics;
    final range = pin.period.span(
      stats.today,
      stats.first,
      stats.today,
      pin.range,
    );
    final general = switch (pin.metric) {
      PinMetric.tasks =>
        pin.asMetric ? GeneralSource.taskRate : GeneralSource.tasks,
      PinMetric.habits => GeneralSource.habitRate,
      PinMetric.perfect => GeneralSource.perfect,
      PinMetric.reports => GeneralSource.reports,
    };
    final source = pin.trackerId == null
        ? general.id
        : 'tracker:${pin.trackerId}';
    final view = pin.asMetric || pin.unavailableChart != null
        ? WidgetView.metric
        : switch (pin.chart) {
            ChartKind.line => WidgetView.line,
            ChartKind.bar => WidgetView.bar,
            ChartKind.cumulative => WidgetView.line,
            ChartKind.histogram => WidgetView.distribution,
          };
    final resolved = resolveWidgetSource(stats, source);
    final supported = resolved?.views.contains(view) == true
        ? view
        : WidgetView.metric;
    final edit = await editAnalyticsWidget(
      context,
      stats,
      range,
      pin.period,
      todayPin: pin,
      fromToday: true,
      existing: AnalyticsWidgetDefinition(
        sourceId: source,
        view: supported,
        runningTotal:
            supported == WidgetView.line && pin.chart == ChartKind.cumulative,
        measure: resolved?.measures(supported).first ?? WidgetMeasure.total,
        period: pin.period,
        range: pin.range,
      ),
    );
    if (!mounted || edit == null) return;
    final definition = edit.definition;
    setState(() => busy = true);
    try {
      if (edit.pin case final placement?) {
        await widget.config.saveWidget(definition, pin: placement);
      } else {
        await widget.config.unpinCard(pin.id, OdinLayout.windows);
      }
      if (mounted) {
        setState(() {
          readyPins = null;
          loading = _load();
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update pinned widget.')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _editPinnedWidget(
    ChartPin pin,
    AnalyticsWidgetDefinition definition,
  ) async {
    final stats = widget.statistics;
    final edit = await editAnalyticsWidget(
      context,
      stats,
      pin.resolve(definition, stats),
      pin.effectivePeriod(definition),
      existing: definition,
      todayPin: pin,
      fromToday: true,
      fixedPresetCalculation: isCanonicalWidgetPreset(
        definition,
        resolveWidgetSource(stats, definition.sourceId),
      ),
    );
    if (!mounted || edit == null) return;
    setState(() => busy = true);
    try {
      await widget.config.saveWidget(
        edit.definition,
        pin: edit.pin,
        unpinOnWindows: edit.pin == null ? OdinLayout.windows : null,
      );
      if (mounted) {
        setState(() {
          readyPins = null;
          loading = _load();
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update pinned widget.')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _actions(ChartPin pin, List<AnalyticsWidgetDefinition> definitions) =>
      PopupMenuButton<String>(
        tooltip: 'Pinned card options',
        enabled: !busy,
        itemBuilder: (_) => [
          if ((pin.definitionId == null ||
                  _definition(pin, definitions) != null) &&
              _definition(pin, definitions)?.linkedGoal == null &&
              !(pin.definitionId?.startsWith('standard:') ?? false))
            const PopupMenuItem(value: 'edit', child: Text('Edit widget')),
          const PopupMenuItem(value: 'unpin', child: Text('Unpin from Today')),
        ],
        onSelected: (action) async {
          if (action == 'unpin') {
            await widget.config.unpinCard(pin.id, OdinLayout.windows);
          } else if (pin.definitionId == null) {
            await _editLegacyPin(pin);
          } else {
            await _editPinnedWidget(pin, _definition(pin, definitions)!);
          }
        },
      );
}
