import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../today/dashboard_layout.dart';
import '../trackers/tracker.dart';
import '../trackers/tracker_icon_picker.dart';
import '../../app/obsidian.dart';
import 'analytics_config.dart';
import 'analytics_panels.dart';
import 'analytics_widget.dart';
import 'analytics_widget_card.dart';
import 'charts.dart';
import 'widget_visualization_choice.dart';
import 'statistics.dart';

typedef WidgetEdit = ({AnalyticsWidgetDefinition definition, bool alsoPin});

Future<DateSpan?> pickAnalyticsRange(
  BuildContext context,
  DateSpan range,
) async {
  final selected = await showDateRangePicker(
    context: context,
    firstDate: DateTime(1),
    lastDate: DateTime(9999, 12, 31),
    initialDateRange: DateTimeRange(start: range.start, end: range.end),
  );
  return selected == null ? null : (start: selected.start, end: selected.end);
}

Future<WidgetEdit?> editAnalyticsWidget(
  BuildContext context,
  Statistics stats,
  DateSpan follow,
  StatsPeriod insightsPeriod, {
  String? sourceId,
  ChartKind? chart,
  WidgetView? initialView,
  AnalyticsWidgetDefinition? existing,
  bool directPin = false,
  List<ComputedSource> computed = const [],
  Future<ComputedSource?> Function()? createCombined,
}) => showDialog<WidgetEdit>(
  context: context,
  builder: (context) => _WidgetEditor(
    stats,
    follow,
    insightsPeriod,
    sourceId,
    chart,
    initialView,
    existing,
    directPin,
    computed,
    createCombined,
  ),
);

class _WidgetEditor extends StatefulWidget {
  const _WidgetEditor(
    this.stats,
    this.follow,
    this.insightsPeriod,
    this.sourceId,
    this.chart,
    this.initialView,
    this.existing,
    this.directPin,
    this.computed,
    this.createCombined,
  );
  final Statistics stats;
  final DateSpan follow;
  final StatsPeriod insightsPeriod;
  final String? sourceId;
  final ChartKind? chart;
  final WidgetView? initialView;
  final AnalyticsWidgetDefinition? existing;
  final bool directPin;
  final List<ComputedSource> computed;
  final Future<ComputedSource?> Function()? createCombined;

  @override
  State<_WidgetEditor> createState() => _WidgetEditorState();
}

class _WidgetEditorState extends State<_WidgetEditor> {
  late final computed = [...widget.computed];
  List<WidgetSource> get sources => [
    for (final item in computed)
      if (item.operands(widget.stats) case (final left, _))
        WidgetSource.fromComputed(item, left.unit),
    for (final item in GeneralSource.values)
      if (item != GeneralSource.reports ||
          widget.stats.totals(widget.follow).expectedReports > 0 ||
          widget.stats.totals(widget.follow).reports > 0 ||
          widget.existing?.sourceId == item.id)
        WidgetSource.general(item),
    for (final archived in [false, true])
      for (final item in widget.stats.facts.trackers.trackers)
        if ((item.archived != null) == archived) WidgetSource.tracker(item),
  ];
  late final originalSource = widget.existing?.sourceId ?? widget.sourceId;
  late WidgetSource? source = originalSource == null
      ? sources.firstWhere(
          (item) =>
              widget.initialView == null ||
              item.views.contains(widget.initialView),
          orElse: () => sources.first,
        )
      : sources.where((s) => s.id == originalSource).firstOrNull;
  late WidgetView view =
      widget.existing?.view ??
      widget.initialView ??
      switch (widget.chart) {
        ChartKind.line => WidgetView.line,
        ChartKind.bar => WidgetView.bar,
        ChartKind.cumulative => WidgetView.cumulative,
        ChartKind.histogram => WidgetView.distribution,
        null =>
          source?.tracker?.kind == TrackerKind.text
              ? WidgetView.journal
              : WidgetView.metric,
      };
  late WidgetMeasure? measure = widget.existing?.measure;
  late StatsPeriod? period =
      widget.existing?.period ??
      (widget.directPin ? widget.insightsPeriod : null);
  late DateSpan? custom =
      widget.existing?.range ??
      (period == StatsPeriod.custom ? widget.follow : null);
  late WidgetGrouping grouping =
      widget.existing?.grouping ?? WidgetGrouping.auto;
  late bool upper = widget.existing?.upperLimit ?? false;
  late int? rolling = widget.existing?.rolling;
  late String? compareTrackerId = widget.existing?.compareTrackerId;
  late bool showLimit = widget.existing?.showLimit ?? false;
  late bool ring = widget.existing?.ring ?? false;
  late bool metricComparison = widget.existing?.metricComparison ?? false;
  late int? bins = widget.existing?.bins;
  late int historyRows = widget.existing?.historyRows ?? 5;
  late bool percentChange = widget.existing?.percentChange ?? false;
  late final comparisonMetrics = [...?widget.existing?.comparisonMetrics];
  String? adjustment;
  int periodFieldRevision = 0;
  bool alsoPin = false;
  late final title = TextEditingController(text: widget.existing?.title ?? '');
  late final target = TextEditingController(
    text: widget.existing?.goal?.toString() ?? '',
  );
  final previewId = 'preview';

  @override
  void dispose() {
    title.dispose();
    target.dispose();
    super.dispose();
  }

  void _selectSource(WidgetSource next) => setState(() {
    source = next;
    adjustment = null;
    if (!next.views.contains(view)) {
      view = next.views.first;
      adjustment = 'Display changed to ${view.label} for this source.';
    }
    if (!next.measures(view).contains(measure)) measure = null;
    rolling = null;
    comparisonMetrics.removeWhere((item) => item.sourceId == next.id);
  });

  String _sourceGroup(WidgetSource item) => switch (item.general) {
    GeneralSource.taskRate || GeneralSource.tasks => 'Tasks',
    GeneralSource.habitRate => 'Habits',
    _ when item.general != null => 'Daily performance',
    _ when item.computed != null => 'Combined sources',
    _ when item.tracker?.archived != null => 'Archived trackers',
    _ => 'Your trackers',
  };

  Future<void> _chooseSource() async {
    var search = '';
    final chosen = await showDialog<Object>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final sections = <String, List<WidgetSource>>{};
          for (final item in sources) {
            final group = _sourceGroup(item);
            if ('${item.title} $group'.toLowerCase().contains(search)) {
              (sections[group] ??= []).add(item);
            }
          }
          return AnalyticsDialog(
            title: 'What to track',
            width: 460,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search sources',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (value) =>
                      update(() => search = value.trim().toLowerCase()),
                ),
                for (final section in sections.entries) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      section.key,
                      style: const TextStyle(color: secondary),
                    ),
                  ),
                  for (final item in section.value)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: TrackerGlyph(
                        item.tracker?.icon ??
                            (item.computed == null
                                ? TrackerIcon.chartLine
                                : TrackerIcon.sigma),
                        size: 20,
                      ),
                      title: Text(item.title),
                      subtitle: item.tracker == null
                          ? null
                          : Text(item.tracker!.kind.label),
                      selected: source?.id == item.id,
                      onTap: () => Navigator.pop(context, item),
                    ),
                ],
                if (sections.isEmpty) const Text('No matching sources.'),
              ],
            ),
            actions: [
              if (widget.createCombined != null)
                TextButton.icon(
                  onPressed: () => Navigator.pop(context, true),
                  icon: const Icon(Icons.functions),
                  label: const Text('Create combined source'),
                ),
            ],
          );
        },
      ),
    );
    if (!mounted) return;
    if (chosen is WidgetSource) _selectSource(chosen);
    if (chosen == true) {
      final result = await widget.createCombined!();
      if (!mounted || result == null) return;
      computed.add(result);
      if (result.operands(widget.stats) case (final left, _)) {
        _selectSource(WidgetSource.fromComputed(result, left.unit));
      }
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = OdinLayout.windows && box.maxWidth >= 820;
      final allowed = source?.views ?? const <WidgetView>[];
      final selected = allowed.contains(view) ? view : allowed.firstOrNull;
      final measures = selected == null
          ? const <WidgetMeasure>[]
          : source!.measures(selected);
      final aggregate = measures.contains(measure)
          ? measure!
          : measures.firstOrNull;
      final goal = double.tryParse(target.text);
      final needsGoal = selected == WidgetView.goal;
      final canRoll =
          selected == WidgetView.line &&
          aggregate == WidgetMeasure.average &&
          [
            TrackerKind.counter,
            TrackerKind.duration,
            TrackerKind.numeric,
            TrackerKind.rating,
            TrackerKind.limit,
          ].contains(source?.tracker?.kind);
      final chart = selected?.trend == true;
      final compatible = chart && source != null
          ? widget.stats.facts.trackers.trackers
                .where(source!.compatibleSeries)
                .toList()
          : const <Tracker>[];
      final compare = compatible
          .where((item) => item.id == compareTrackerId)
          .firstOrNull;
      final canShowLimit =
          selected == WidgetView.line &&
          aggregate == WidgetMeasure.average &&
          source?.tracker?.kind == TrackerKind.limit;
      final canCompare =
          selected == WidgetView.metric &&
          source?.tracker?.kind != TrackerKind.time;
      final history =
          selected == WidgetView.history || selected == WidgetView.journal;
      final comparison = selected == WidgetView.comparison;
      final rows = [
        for (final (index, metric) in comparisonMetrics.indexed)
          (
            index,
            metric,
            sources.where((item) => item.id == metric.sourceId).firstOrNull,
          ),
      ];
      final rowSources = sources.where(
        (item) =>
            item.views.contains(WidgetView.comparison) &&
            item.id != source?.id &&
            !comparisonMetrics.any((metric) => metric.sourceId == item.id),
      );
      final editable = selected != null && aggregate != null;
      final valid =
          editable && (!needsGoal || goal != null && goal.isFinite && goal > 0);
      final previewRange =
          period?.span(
            widget.stats.today,
            widget.stats.first,
            widget.stats.today,
            custom,
          ) ??
          widget.follow;
      final groupings = {
        ...groupingChoices(widget.stats.elapsed(previewRange)),
        grouping,
      };
      AnalyticsWidgetDefinition definition(String? id) =>
          AnalyticsWidgetDefinition(
            id: id,
            sourceId: source!.id,
            view: selected!,
            measure: aggregate!,
            title: title.text.trim(),
            period: period,
            range: period == StatsPeriod.custom ? custom : null,
            grouping: selected.trend ? grouping : WidgetGrouping.auto,
            rolling: canRoll ? rolling : null,
            goal: needsGoal && goal != null && goal.isFinite && goal > 0
                ? goal
                : null,
            upperLimit: needsGoal && upper,
            compareTrackerId: compare?.id,
            showLimit: canShowLimit && showLimit,
            ring: needsGoal && ring,
            metricComparison: canCompare && metricComparison,
            bins: selected == WidgetView.distribution ? bins : null,
            comparisonMetrics: comparison
                ? [
                    for (final metric in comparisonMetrics)
                      if (metric.sourceId != source!.id) metric,
                  ]
                : const [],
            percentChange: comparison && percentChange,
            historyRows: history ? historyRows : 5,
          );

      final preview = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          const Text('Live preview'),
          if (editable)
            AnalyticsWidgetCard(
              definition(previewId),
              widget.stats,
              definition(previewId).resolve(widget.stats, widget.follow),
              period ?? widget.insightsPeriod,
              computed: computed,
            )
          else
            const Text('Choose an available data source.'),
        ],
      );
      final fields = Column(
        spacing: 12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InputDecorator(
            decoration: const InputDecoration(
              labelText: 'What to track',
              contentPadding: EdgeInsets.zero,
            ),
            child: InkWell(
              onTap: _chooseSource,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  spacing: 8,
                  children: [
                    TrackerGlyph(
                      source?.tracker?.icon ?? TrackerIcon.chartLine,
                      size: 20,
                    ),
                    Expanded(
                      child: Text(
                        source == null
                            ? 'Choose a source'
                            : [
                                source!.title,
                                if (source!.tracker case final tracker?)
                                  tracker.kind.label,
                              ].join(' ? '),
                      ),
                    ),
                    const Icon(Icons.expand_more),
                  ],
                ),
              ),
            ),
          ),
          if (allowed.isNotEmpty) ...[
            const Text('Display as'),
            LayoutBuilder(
              builder: (context, box) {
                final columns =
                    box.maxWidth >=
                        290 * MediaQuery.textScalerOf(context).scale(1)
                    ? 3
                    : 2;
                return Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final item in allowed)
                      SizedBox(
                        width: (box.maxWidth - 6 * (columns - 1)) / columns,
                        child: WidgetVisualizationChoice(
                          item,
                          item == selected,
                          () => setState(() {
                            view = item;
                            adjustment = null;
                            if (!source!.measures(item).contains(measure)) {
                              measure = null;
                            }
                          }),
                        ),
                      ),
                  ],
                );
              },
            ),
            if (selected != null)
              Text(selected.hint, style: const TextStyle(color: secondary)),
            if (adjustment != null)
              Text(adjustment!, style: const TextStyle(color: secondary)),
            if (selected != WidgetView.history &&
                selected != WidgetView.journal &&
                selected != WidgetView.distribution &&
                selected != WidgetView.board &&
                selected != WidgetView.heatmap)
              if (measures.length == 1)
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Calculate'),
                  child: Text(aggregate!.label),
                )
              else
                _field('Calculate', aggregate, [
                  for (final item in measures) (item, item.label),
                ], (value) => setState(() => measure = value)),
            if (aggregate == WidgetMeasure.average)
              Text(
                source?.tracker?.kind == TrackerKind.duration
                    ? 'Average recorded duration'
                    : 'Average of recorded values',
                style: const TextStyle(color: secondary),
              ),
          ],
          _field(
            'Time period',
            period?.name ?? 'follow',
            [
              if (!widget.directPin) ('follow', 'Use page period'),
              for (final item in StatsPeriod.values) (item.name, item.label),
            ],
            (value) async {
              final next = value == 'follow'
                  ? null
                  : StatsPeriod.values.byName(value);
              if (next == StatsPeriod.custom) {
                final picked = await pickAnalyticsRange(
                  context,
                  custom ?? widget.follow,
                );
                if (!mounted) return;
                if (picked == null) {
                  setState(() => periodFieldRevision++);
                  return;
                }
                custom = picked;
              }
              setState(() => period = next);
            },
            revision: periodFieldRevision,
          ),
          if (period == null)
            const Text(
              'Follows the period and date selected in Insights.',
              style: TextStyle(color: secondary),
            ),
          if (period == StatsPeriod.custom && custom != null)
            TextButton(
              onPressed: () async {
                final picked = await pickAnalyticsRange(context, custom!);
                if (mounted && picked != null) setState(() => custom = picked);
              },
              child: Text(spanLabel(context, custom!)),
            ),
          if (needsGoal) ...[
            TextField(
              controller: target,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Target (${source!.unit(aggregate!)})',
              ),
              onChanged: (_) => setState(() {}),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Upper limit'),
              value: upper,
              onChanged: (value) => setState(() => upper = value),
            ),
          ],
          if (needsGoal)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show as ring'),
              value: ring,
              onChanged: (value) => setState(() => ring = value),
            ),
          if (comparison) ...[
            for (final (index, metric, item) in rows)
              Row(
                children: [
                  Expanded(
                    child: item == null
                        ? const Text('Source unavailable')
                        : _field(
                            item.title,
                            metric.measure,
                            [
                              for (final value in item.measures(
                                WidgetView.comparison,
                              ))
                                (value, value.label),
                            ],
                            (value) => setState(
                              () => comparisonMetrics[index] = (
                                sourceId: item.id,
                                measure: value,
                              ),
                            ),
                          ),
                  ),
                  IconButton(
                    tooltip: 'Remove statistic',
                    onPressed: () =>
                        setState(() => comparisonMetrics.removeAt(index)),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            if (rowSources.isNotEmpty)
              _field<String>(
                'Add another statistic',
                null,
                [for (final item in rowSources) (item.id, item.title)],
                (id) => setState(() {
                  final item = sources.firstWhere((item) => item.id == id);
                  comparisonMetrics.add((
                    sourceId: item.id,
                    measure: item.measures(WidgetView.comparison).first,
                  ));
                }),
              ),
          ],
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Advanced settings'),
            subtitle:
                widget.existing != null &&
                    (title.text.isNotEmpty ||
                        grouping != WidgetGrouping.auto ||
                        rolling != null ||
                        compareTrackerId != null ||
                        showLimit ||
                        metricComparison ||
                        bins != null ||
                        historyRows != 5 ||
                        percentChange)
                ? const Text('Contains saved settings')
                : null,
            children: [
              Column(
                spacing: 12,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (selected?.trend == true && groupings.length > 1)
                    _field('Group by', grouping, [
                      for (final item in groupings) (item, item.label),
                    ], (value) => setState(() => grouping = value)),
                  TextField(
                    controller: title,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Widget title (optional)',
                    ),
                  ),
                  if (canCompare)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Compare with previous period'),
                      value: metricComparison,
                      onChanged: (value) =>
                          setState(() => metricComparison = value),
                    ),
                  if (canShowLimit)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Show historical limit'),
                      value: showLimit,
                      onChanged: (value) => setState(() => showLimit = value),
                    ),
                  if (compatible.isNotEmpty)
                    _field(
                      'Add another series',
                      compare?.id ?? '',
                      [
                        ('', 'None'),
                        for (final item in compatible) (item.id, item.title),
                      ],
                      (value) => setState(
                        () => compareTrackerId = value.isEmpty ? null : value,
                      ),
                    ),
                  if (compatible.isNotEmpty)
                    const Text(
                      'Display another compatible tracker on the same chart.',
                      style: TextStyle(color: secondary),
                    ),
                  if (comparison)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Show relative change'),
                      value: percentChange,
                      onChanged: (value) =>
                          setState(() => percentChange = value),
                    ),
                  if (history)
                    _field('Preview rows', historyRows, [
                      for (final rows in [3, 5, 10]) (rows, '$rows'),
                    ], (value) => setState(() => historyRows = value)),
                  if (selected == WidgetView.distribution)
                    _field(
                      'Histogram bins',
                      bins ?? 0,
                      [
                        (0, 'Auto'),
                        for (final n in [4, 8, 12, 16]) (n, '$n bins'),
                      ],
                      (value) =>
                          setState(() => bins = value == 0 ? null : value),
                    ),
                  if (canRoll)
                    _field(
                      'Moving average',
                      rolling ?? 0,
                      [
                        (0, 'Off'),
                        for (final days in [7, 30, 90]) (days, '$days days'),
                      ],
                      (value) =>
                          setState(() => rolling = value == 0 ? null : value),
                    ),
                ],
              ),
            ],
          ),
          if (widget.existing == null && !widget.directPin)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Also pin to Today'),
              value: alsoPin,
              onChanged: (checked) =>
                  setState(() => alsoPin = checked ?? false),
            ),
        ],
      );
      final label = widget.directPin
          ? 'Pin to Today'
          : widget.existing != null
          ? 'Save changes'
          : 'Create widget';
      return AnalyticsDialog(
        title: widget.directPin
            ? 'Pin to Today'
            : widget.existing != null
            ? 'Edit widget'
            : 'Create widget',
        width: wide ? 920 : 480,
        fullscreen: !OdinLayout.windows,
        content: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 20,
                children: [
                  Expanded(flex: 4, child: fields),
                  Expanded(flex: 6, child: preview),
                ],
              )
            : Column(
                spacing: 20,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [preview, fields],
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: !valid
                ? null
                : () => Navigator.pop(context, (
                    definition: definition(widget.existing?.id),
                    alsoPin: alsoPin,
                  )),
            child: Text(label),
          ),
        ],
      );
    },
  );
}

class AnalyticsDialog extends StatelessWidget {
  const AnalyticsDialog({
    required this.title,
    required this.width,
    required this.content,
    required this.actions,
    this.fullscreen = false,
    super.key,
  });

  final String title;
  final double width;
  final Widget content;
  final List<Widget> actions;
  final bool fullscreen;

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: EdgeInsets.all(fullscreen ? 16 : 20),
      child: Column(
        mainAxisSize: fullscreen ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          Flexible(
            fit: fullscreen ? FlexFit.tight : FlexFit.loose,
            child: SingleChildScrollView(child: content),
          ),
          if (actions.isNotEmpty) ...[
            const Divider(height: 1),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: actions,
            ),
          ],
        ],
      ),
    );
    if (fullscreen) {
      return Dialog.fullscreen(child: SafeArea(child: body));
    }
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: SizedBox(width: width, child: body),
    );
  }
}

Widget _field<T>(
  String label,
  T? value,
  List<(T, String)> options,
  ValueChanged<T> change, {
  int revision = 0,
}) => DropdownButtonFormField<T>(
  key: ValueKey((label, value, options.length, revision)),
  initialValue: value,
  isExpanded: true,
  decoration: InputDecoration(labelText: label),
  items: [
    for (final (id, name) in options)
      DropdownMenuItem(
        value: id,
        child: Text(name, overflow: TextOverflow.ellipsis),
      ),
  ],
  onChanged: (next) {
    if (next != null) change(next);
  },
);

Future<WidgetPlacement?> chooseOverviewPeriod(
  BuildContext context,
  WidgetPlacement placement,
  DateSpan initialRange,
) {
  var period = placement.period;
  var range = placement.range ?? initialRange;
  var revision = 0;
  return showDialog<WidgetPlacement>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AnalyticsDialog(
        title: 'Overview placement period',
        width: 360,
        content: Column(
          spacing: 8,
          children: [
            _field(
              'Period',
              period?.name ?? '',
              [
                ('', 'Use widget period'),
                for (final item in StatsPeriod.values) (item.name, item.label),
              ],
              (value) async {
                final next = value.isEmpty
                    ? null
                    : StatsPeriod.values.byName(value);
                if (next == StatsPeriod.custom) {
                  final picked = await pickAnalyticsRange(context, range);
                  if (!context.mounted) return;
                  if (picked == null) {
                    update(() => revision++);
                    return;
                  }
                  range = picked;
                }
                update(() => period = next);
              },
              revision: revision,
            ),
            if (period == StatsPeriod.custom)
              TextButton(
                onPressed: () async {
                  final picked = await pickAnalyticsRange(context, range);
                  if (context.mounted && picked != null) {
                    update(() => range = picked);
                  }
                },
                child: Text(spanLabel(context, range)),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              context,
              placement.withPeriod(
                period,
                period == StatsPeriod.custom ? range : null,
              ),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}

Future<ChartPin?> chooseWidgetPin(
  BuildContext context,
  AnalyticsWidgetDefinition definition,
  Statistics stats,
  StatsPeriod initialPeriod,
  DateSpan initialRange, {
  ChartPin? existing,
}) {
  var period = existing?.period ?? definition.period ?? initialPeriod;
  var revision = 0;
  var range = existing?.range ?? definition.range ?? initialRange;
  var width =
      existing?.width ??
      (definition.view == WidgetView.metric
          ? PanelWidth.single
          : PanelWidth.full);
  final widths = definition.view == WidgetView.metric
      ? [
          PanelWidth.single,
          if (OdinLayout.windows) PanelWidth.wide,
          PanelWidth.full,
        ]
      : [if (OdinLayout.windows) PanelWidth.wide, PanelWidth.full];
  if (!widths.contains(width)) width = widths.first;
  return showDialog<ChartPin>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        scrollable: true,
        title: Text(existing == null ? 'Pin to Today' : 'Today placement'),
        content: SizedBox(
          width: 360,
          child: Column(
            spacing: 12,
            children: [
              _field(
                'Period',
                period,
                [for (final item in StatsPeriod.values) (item, item.label)],
                (next) async {
                  if (next == StatsPeriod.custom) {
                    final picked = await pickAnalyticsRange(context, range);
                    if (!context.mounted) return;
                    if (picked == null) {
                      update(() => revision++);
                      return;
                    }
                    range = picked;
                  }
                  update(() => period = next);
                },
                revision: revision,
              ),
              if (period == StatsPeriod.custom)
                TextButton(
                  onPressed: () async {
                    final picked = await pickAnalyticsRange(context, range);
                    if (context.mounted && picked != null) {
                      update(() => range = picked);
                    }
                  },
                  child: Text(spanLabel(context, range)),
                )
              else
                Text(
                  spanLabel(
                    context,
                    period.span(stats.today, stats.first, stats.today, range),
                  ),
                ),
              _field('Width', width, [
                for (final item in widths) (item, item.label),
              ], (next) => update(() => width = next)),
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
                id: existing?.id,
                hidden: existing?.hidden ?? false,
                definitionId: definition.id,
                platform: existing == null
                    ? AnalyticsConfig.platformName(OdinLayout.windows)
                    : existing.platform,
                period: period,
                range: period == StatsPeriod.custom ? range : null,
                width: width,
                chart: existing?.chart ?? ChartKind.line,
              ),
            ),
            child: Text(existing == null ? 'Pin' : 'Save'),
          ),
        ],
      ),
    ),
  );
}
