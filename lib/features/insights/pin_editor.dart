import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../today/dashboard.dart';
import '../today/dashboard_grid.dart';
import '../today/dashboard_layout.dart';
import '../trackers/tracker.dart';
import 'analytics_config.dart';
import '../goals/goal_editor.dart';
import '../goals/goal_card.dart';
import '../goals/goal_repository.dart';
import 'analytics_panels.dart';
import 'analytics_widget.dart';
import 'analytics_widget_card.dart';
import 'analytics_widget_editor.dart';
import 'charts.dart';
import 'statistics.dart';
import 'widget_presets.dart';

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
    this.draft,
    this.onRearrange,
    super.key,
  });
  final Statistics statistics;
  final DateTime now;
  final AnalyticsConfig config;
  final bool editing;
  final List<ChartPin>? draft;
  final void Function(List<ChartPin> next, Set<String> initialIds)? onRearrange;
  final ValueChanged<DateTime> openDay;

  @override
  State<PinnedStatistics> createState() => _PinnedStatisticsState();
}

class _PinnedStatisticsState extends State<PinnedStatistics> {
  late Future<
    ({List<ChartPin> pins, List<AnalyticsWidgetDefinition> definitions})
  >
  loading = _load();

  Future<({List<ChartPin> pins, List<AnalyticsWidgetDefinition> definitions})>
  _load() async => (
    pins: await widget.config.pins(),
    definitions: await widget.config.definitions(),
  );

  GoalRepository get _goals => GoalRepository(widget.config.db);

  @override
  void initState() {
    super.initState();
    _goals.changes.addListener(_refreshGoals);
  }

  @override
  void dispose() {
    _goals.changes.removeListener(_refreshGoals);
    super.dispose();
  }

  void _refreshGoals() {
    if (mounted) {
      setState(() {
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
    if (oldWidget.editing && !widget.editing) loading = _load();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: loading,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () => setState(() {
            loading = _load();
          }),
          child: const Text('Could not load pinned widgets. Retry'),
        );
      }
      final stored = snapshot.data?.pins ?? const <ChartPin>[];
      final ids = stored.map((pin) => pin.id).toSet();
      final pins =
          widget.draft?.where((pin) => ids.contains(pin.id)).toList() ?? stored;
      final definitions =
          snapshot.data?.definitions ?? const <AnalyticsWidgetDefinition>[];
      return DashboardGrid([
        for (final (index, pin) in pins.indexed)
          if (_onPlatform(pin) && (widget.editing || !pin.hidden))
            (
              id: ValueKey(pin.id),
              width: _width(pin, definitions),
              child: _card(
                context,
                pin,
                definitions,
                _actions(pins, index, definitions, ids),
              ),
            ),
      ]);
    },
  );

  AnalyticsWidgetDefinition? _definition(
    ChartPin pin,
    List<AnalyticsWidgetDefinition> definitions,
  ) => definitions.where((item) => item.id == pin.definitionId).firstOrNull;

  PanelWidth _width(ChartPin pin, List<AnalyticsWidgetDefinition> definitions) {
    final definition = _definition(pin, definitions);
    if (definition == null || definition.view == WidgetView.metric) {
      return pin.width;
    }
    if (!OdinLayout.windows) return PanelWidth.full;
    return pin.width == PanelWidth.single ? PanelWidth.wide : pin.width;
  }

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
      if (pin.hidden) {
        return Panel(
          definition.title.isEmpty
              ? resolveWidgetSource(stats, definition.sourceId)?.title ??
                    'Analytics widget'
              : definition.title,
          const Text('Hidden'),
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
      );
    }
    final title =
        tracker?.title ??
        (pin.trackerId == null ? pin.metric.label : 'Tracker unavailable');
    Widget? child;
    if (!widget.editing &&
        pin.metric == PinMetric.reports &&
        pin.trackerId == null) {
      final data = stats.totals(span);
      if (data.expectedReports == 0 && data.reports == 0) {
        return const SizedBox.shrink();
      }
    }
    if (pin.hidden) {
      child = const Text('Hidden');
    } else if (pin.unavailableChart != null) {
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
      await widget.config.saveWidget(
        definition,
        pin: pin.copyWith(
          definitionId: definition.id,
          period: definition.period,
          range: definition.range,
        ),
      );
      if (mounted) {
        setState(() {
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
      fixedPresetCalculation: isCanonicalWidgetPreset(
        definition,
        resolveWidgetSource(stats, definition.sourceId),
      ),
    );
    if (!mounted || edit == null) return;
    setState(() => busy = true);
    try {
      await widget.config.saveWidget(edit.definition);
      if (mounted) {
        setState(() {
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

  Widget _actions(
    List<ChartPin> pins,
    int index,
    List<AnalyticsWidgetDefinition> definitions,
    Set<String> initialIds,
  ) {
    final pin = pins[index];
    final definition = _definition(pin, definitions);
    final earlier = pins.take(index).toList().lastIndexWhere(_onPlatform);
    final later = pins.indexWhere(_onPlatform, index + 1);

    return PopupMenuButton<String>(
      tooltip: widget.editing
          ? 'Customize pinned panel'
          : 'Pinned panel options',
      enabled: !busy,
      itemBuilder: (_) => [
        if (!widget.editing) ...[
          if (definition == null)
            const PopupMenuItem(value: 'repair', child: Text('Widget settings'))
          else ...[
            PopupMenuItem(
              value: 'settings',
              child: Text(
                definition.view == WidgetView.goal
                    ? 'Goal settings'
                    : 'Widget settings',
              ),
            ),
            if (definition.linkedGoal != null)
              const PopupMenuItem(value: 'expand', child: Text('Expand')),
          ],
        ] else ...[
          if (definition != null && definition.linkedGoal == null)
            const PopupMenuItem(
              value: 'placement',
              child: Text('Edit Today placement'),
            ),
          for (final width in PanelWidth.values)
            if (definition == null ||
                definition.view == WidgetView.metric ||
                width != PanelWidth.single)
              CheckedPopupMenuItem(
                checked: pin.width == width,
                value: width.name,
                child: Text(width.label),
              ),
          PopupMenuItem(
            value: 'earlier',
            enabled: earlier >= 0,
            child: const Text('Move earlier'),
          ),
          PopupMenuItem(
            value: 'later',
            enabled: later >= 0,
            child: const Text('Move later'),
          ),
          PopupMenuItem(
            value: 'visibility',
            child: Text(pin.hidden ? 'Show panel' : 'Hide panel'),
          ),
          const PopupMenuItem(value: 'remove', child: Text('Unpin')),
        ],
      ],
      onSelected: (action) async {
        final next = [...pins];
        switch (action) {
          case 'earlier':
            next[earlier] = pin;
            next[index] = pins[earlier];
          case 'later':
            next[later] = pin;
            next[index] = pins[later];
          case 'settings':
            if (definition?.linkedGoal case final goal?) {
              try {
                await editLinkedGoal(
                  context,
                  _goals,
                  widget.statistics,
                  goal,
                  now: widget.now,
                );
              } catch (_) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Could not update goal.')),
                  );
                }
              }
              return;
            }
            await _editPinnedWidget(pin, definition!);
            return;
          case 'expand':
            await showGoalDetails(
              context,
              definition!.linkedGoal!,
              widget.statistics,
            );
            return;
          case 'repair':
            await _editLegacyPin(pin);
            return;
          case 'placement':
            final stats = widget.statistics;
            final selected = await chooseWidgetPin(
              context,
              definition!,
              stats,
              existing: pin,
            );
            if (!mounted || selected == null) return;
            next[index] = selected;
          case 'visibility':
            next[index] = pin.copyWith(hidden: !pin.hidden);
          case 'remove':
            next.removeAt(index);
          default:
            next[index] = pin.copyWith(width: PanelWidth.values.byName(action));
        }
        widget.onRearrange?.call(next, initialIds);
      },
    );
  }
}
