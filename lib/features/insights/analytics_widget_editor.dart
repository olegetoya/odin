import 'dart:math' as math;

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

typedef WidgetEdit = ({
  AnalyticsWidgetDefinition definition,
  bool alsoPin,
  WidgetPlacement? placement,
});

Future<WidgetEdit?> editAnalyticsWidget(
  BuildContext context,
  Statistics stats,
  DateSpan follow,
  StatsPeriod insightsPeriod, {
  String? sourceId,
  ChartKind? chart,
  WidgetView? initialView,
  AnalyticsWidgetDefinition? existing,
  WidgetPlacement? placement,
  ChartPin? todayPin,
  bool fixedPresetCalculation = true,
  bool directPin = false,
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
    placement,
    todayPin,
    fixedPresetCalculation,
    directPin,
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
    this.placement,
    this.todayPin,
    this.fixedPresetCalculation,
    this.directPin,
  );
  final Statistics stats;
  final DateSpan follow;
  final StatsPeriod insightsPeriod;
  final String? sourceId;
  final ChartKind? chart;
  final WidgetView? initialView;
  final AnalyticsWidgetDefinition? existing;
  final WidgetPlacement? placement;
  final ChartPin? todayPin;
  final bool fixedPresetCalculation;
  final bool directPin;

  @override
  State<_WidgetEditor> createState() => _WidgetEditorState();
}

class _WidgetEditorState extends State<_WidgetEditor> {
  late final sources = [
    for (final item in GeneralSource.values)
      if (originalSource == item.id ||
          (widget.existing?.comparisonMetrics.any(
                (row) => row.sourceId == item.id,
              ) ??
              false))
        WidgetSource.general(item),
    for (final archived in [false, true])
      for (final item in widget.stats.facts.trackers.trackers)
        if ((item.archived != null) == archived) WidgetSource.tracker(item),
  ];
  late final originalSource = widget.existing?.sourceId ?? widget.sourceId;
  late WidgetSource? source = originalSource == null
      ? sources
                .where(
                  (item) =>
                      item.tracker?.archived == null &&
                      (widget.initialView == null ||
                          item.views.contains(widget.initialView)),
                )
                .firstOrNull ??
            sources
                .where(
                  (item) =>
                      widget.initialView == null ||
                      item.views.contains(widget.initialView),
                )
                .firstOrNull ??
            sources.firstOrNull
      : sources.where((s) => s.id == originalSource).firstOrNull;
  late WidgetView view =
      widget.existing?.view ??
      widget.initialView ??
      switch (widget.chart) {
        ChartKind.line => WidgetView.line,
        ChartKind.bar => WidgetView.bar,
        ChartKind.cumulative => WidgetView.line,
        ChartKind.histogram => WidgetView.distribution,
        null => WidgetView.metric,
      };
  late WidgetMeasure? measure = widget.existing?.measure;
  late String periodChoice = initialPeriodChoice;

  String get initialPeriodChoice {
    if (placementPeriod) {
      final placement = widget.placement!;
      if (placement.followPage) return 'follow';
      if (placement.period == null && widget.existing?.period != null) {
        return 'inherit';
      }
    }
    return initialPeriod?.name ??
        (settings
            ? 'follow'
            : widget.directPin
            ? StatsPeriod.last30.name
            : 'follow');
  }

  StatsPeriod? get period => switch (periodChoice) {
    'follow' => null,
    'inherit' => widget.existing?.period,
    _ => StatsPeriod.values.byName(periodChoice),
  };

  late DateSpan? custom =
      (todayPeriod ? widget.todayPin?.range : null) ??
      widget.placement?.range ??
      widget.existing?.range;

  DateSpan get effectiveRange => custom ?? widget.follow;

  late WidgetGrouping grouping =
      widget.existing?.grouping ?? WidgetGrouping.auto;
  late bool runningTotal =
      widget.existing?.runningTotal ?? (widget.chart == ChartKind.cumulative);
  late int? rolling = widget.existing?.rolling;
  late String? compareTrackerId = widget.existing?.compareTrackerId;
  late bool showLimit = widget.existing?.showLimit ?? false;
  late bool metricComparison = widget.existing?.metricComparison ?? false;
  late int? bins = widget.existing?.bins;
  late bool percentChange = widget.existing?.percentChange ?? false;
  late final comparisonMetrics = [...?widget.existing?.comparisonMetrics];
  String? adjustment;
  bool comparisonInitialized = false;
  bool get settings => widget.existing != null;
  bool get placementPeriod => widget.placement != null;
  bool get todayPeriod => widget.todayPin != null;
  bool get showPeriod => !todayPeriod;
  StatsPeriod? get initialPeriod =>
      (todayPeriod ? widget.todayPin?.period : null) ??
      widget.placement?.period ??
      widget.existing?.period;

  void _initializeComparison() {
    if (comparisonInitialized) return;
    comparisonInitialized = true;
    if (source case final item?
        when item.views.contains(WidgetView.comparison)) {
      final choices = item.measures(WidgetView.comparison);
      comparisonMetrics.insert(0, (
        sourceId: item.id,
        measure: choices.contains(measure) ? measure! : choices.first,
      ));
    }
  }

  List<Widget> _comparisonFields(Map<String, WidgetSource> available) => [
    for (final (index, row) in comparisonMetrics.indexed)
      Row(
        spacing: 8,
        children: [
          TrackerGlyph(
            available[row.sourceId]?.tracker?.icon ?? TrackerIcon.chartLine,
            size: 18,
          ),
          Expanded(
            child: Text(available[row.sourceId]?.title ?? 'Source unavailable'),
          ),
          if (available[row.sourceId] case final item?)
            if (item.measures(WidgetView.comparison).length > 1)
              Expanded(
                child: analyticsField(
                  'Calculate',
                  row.measure,
                  [
                    for (final option in item.measures(WidgetView.comparison))
                      (option, item.measureLabel(option)),
                  ],
                  (value) => setState(
                    () => comparisonMetrics[index] = (
                      sourceId: row.sourceId,
                      measure: value,
                    ),
                  ),
                ),
              )
            else
              Expanded(child: Text(item.measureLabel(row.measure))),
          if (available[row.sourceId] case final item?)
            Text(
              item.unit(row.measure),
              style: const TextStyle(color: secondary),
            ),
          if (available[row.sourceId]?.general != null)
            IconButton(
              tooltip: 'Remove ${available[row.sourceId]!.title}',
              onPressed: () =>
                  setState(() => comparisonMetrics.removeAt(index)),
              icon: const Icon(Icons.close),
            ),
        ],
      ),
  ];

  bool alsoPin = false;
  late final title = TextEditingController(text: widget.existing?.title ?? '');
  final previewId = 'preview';

  @override
  void dispose() {
    title.dispose();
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
  });

  Future<void> _chooseSource() async {
    final multiple = view == WidgetView.comparison;
    final chosen = await chooseAnalyticsSources(
      context,
      sources,
      selectedId: source?.id,
      comparison: multiple ? comparisonMetrics : null,
    );
    if (!mounted || chosen == null) return;
    if (multiple) {
      setState(
        () => comparisonMetrics
          ..clear()
          ..addAll(chosen),
      );
    } else {
      _selectSource(
        sources.firstWhere((item) => item.id == chosen.single.sourceId),
      );
    }
  }

  Widget _titleField() => TextField(
    controller: title,
    onChanged: (_) => setState(() {}),
    decoration: InputDecoration(
      labelText: settings ? 'Widget title' : 'Widget title (optional)',
    ),
  );

  String _calculateDescription(
    WidgetMeasure value,
    WidgetGrouping? group,
    bool autoDay,
  ) {
    if (autoDay && value.rawEquivalent) {
      return 'Daily values here. ${value.label} applies to larger intervals.';
    }
    final calculation = switch (value) {
      WidgetMeasure.total => 'Sum of recorded values',
      WidgetMeasure.average => 'Average of recorded values',
      WidgetMeasure.minimum => 'Smallest recorded value',
      WidgetMeasure.maximum => 'Largest recorded value',
      WidgetMeasure.latest => 'Most recent recorded value',
      _ => value.label,
    };
    return '$calculation ${group == null ? 'in this period' : 'per ${group.label.toLowerCase()}'}';
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide =
          OdinLayout.windows &&
          box.maxWidth >= 820 &&
          (!settings || view.trend || view == WidgetView.comparison);
      const views = [
        WidgetView.metric,
        WidgetView.line,
        WidgetView.bar,
        WidgetView.distribution,
        WidgetView.comparison,
        WidgetView.board,
      ];
      final comparison = view == WidgetView.comparison;
      if (comparison) _initializeComparison();
      final comparisonSources = {
        for (final item in sources)
          if (item.views.contains(WidgetView.comparison)) item.id: item,
      };
      final primary = comparisonMetrics.firstOrNull;
      final activeSource = comparison
          ? comparisonSources[primary?.sourceId]
          : source;
      final selected = view;
      final measures = activeSource == null
          ? const <WidgetMeasure>[]
          : activeSource.measures(selected);
      final requested = comparison ? primary?.measure : measure;
      final aggregate =
          (settings &&
                  selected == WidgetView.metric &&
                  requested == WidgetMeasure.count) ||
              measures.contains(requested)
          ? requested
          : measures.firstOrNull;
      final chart = selected.trend;
      final compatible = chart && activeSource != null
          ? widget.stats.facts.trackers.trackers
                .where(activeSource.compatibleSeries)
                .toList()
          : const <Tracker>[];
      final compare = compatible
          .where((item) => item.id == compareTrackerId)
          .firstOrNull;
      final editable = aggregate != null;
      final valid =
          editable &&
          (!comparison ||
              comparisonMetrics.every(
                (row) => comparisonSources.containsKey(row.sourceId),
              ));
      final previewRange =
          period?.span(
            widget.stats.today,
            widget.stats.first,
            widget.stats.today,
            effectiveRange,
          ) ??
          widget.follow;
      final groupings =
          {...groupingChoices(widget.stats.elapsed(previewRange)), grouping}
            ..removeWhere(
              (item) =>
                  source?.tracker?.kind == TrackerKind.weekly &&
                  item == WidgetGrouping.day,
            );
      final selectedGrouping = groupings.contains(grouping)
          ? grouping
          : WidgetGrouping.auto;
      final effectivePeriod = period ?? widget.insightsPeriod;
      final contentWidth = OdinLayout.windows
          ? math.min(wide ? 920.0 : 480.0, box.maxWidth - 40) - 40
          : box.maxWidth - 32;
      final previewWidth = wide ? (contentWidth - 20) * .6 : contentWidth;
      final effectiveGroup = effectiveWidgetGrouping(
        widget.stats.elapsed(previewRange),
        selectedGrouping,
        pointBudget: widgetChartBudget(previewWidth),
        weekly: activeSource?.tracker?.kind == TrackerKind.weekly,
      );
      final rawDaily = chart && effectiveGroup == WidgetGrouping.day;
      final limitChart =
          selected == WidgetView.line &&
          activeSource?.tracker?.kind == TrackerKind.limit;
      final cumulative =
          selected == WidgetView.line &&
          activeSource?.additive == true &&
          runningTotal;
      final canShowLimit =
          !cumulative &&
          limitChart &&
          aggregate != null &&
          limitLineCompatible(selected, aggregate, effectiveGroup);
      final canRoll =
          !cumulative &&
          selected == WidgetView.line &&
          aggregate?.rawEquivalent == true &&
          (rawDaily || aggregate == WidgetMeasure.average) &&
          activeSource?.tracker != null &&
          activeSource?.tracker?.kind != TrackerKind.time;
      final canCompare =
          selected == WidgetView.metric &&
          aggregate?.streak == false &&
          activeSource?.tracker?.kind != TrackerKind.time &&
          effectivePeriod != StatsPeriod.all &&
          effectivePeriod != StatsPeriod.custom;
      final basicMeasures = measures;
      final legacyMeasure =
          settings &&
          selected == WidgetView.metric &&
          measure == WidgetMeasure.count &&
          !measures.contains(measure);
      final showCalculate =
          !comparison &&
          !cumulative &&
          !legacyMeasure &&
          !(rawDaily && activeSource?.tracker != null) &&
          selected != WidgetView.distribution &&
          selected != WidgetView.board &&
          !(settings &&
              selected == WidgetView.metric &&
              widget.existing?.presetKey != null &&
              widget.fixedPresetCalculation) &&
          basicMeasures.length > 1;
      AnalyticsWidgetDefinition definition(String? id) =>
          AnalyticsWidgetDefinition(
            id: id,
            sourceId: activeSource!.id,
            presetKey: widget.fixedPresetCalculation
                ? widget.existing?.presetKey
                : null,
            view: selected,
            measure: aggregate!,
            title: title.text.trim(),
            period: id != previewId && (placementPeriod || todayPeriod)
                ? widget.existing?.period
                : period,
            range: id != previewId && (placementPeriod || todayPeriod)
                ? widget.existing?.range
                : period == StatsPeriod.custom
                ? effectiveRange
                : null,
            grouping: selected.trend ? selectedGrouping : WidgetGrouping.auto,
            runningTotal: cumulative,
            rolling: selected == WidgetView.line ? rolling : null,
            compareTrackerId: compare?.id,
            showLimit: limitChart && showLimit,
            metricComparison:
                selected == WidgetView.metric &&
                !aggregate.streak &&
                metricComparison,
            bins: selected == WidgetView.distribution ? bins : null,
            comparisonMetrics: comparison
                ? comparisonMetrics.skip(1).toList()
                : const [],
            percentChange: comparison && percentChange,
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
              effectivePeriod,
            )
          else
            Text(
              comparison
                  ? 'Select at least one source.'
                  : 'Choose an available data source.',
            ),
        ],
      );
      final fields = Column(
        spacing: 12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _titleField(),
          if (settings && !comparison)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: TrackerGlyph(
                source?.tracker?.icon ?? TrackerIcon.chartLine,
                size: 24,
              ),
              title: Text(source?.title ?? 'Source unavailable'),
              subtitle: Text(
                [
                  if (source?.tracker case final tracker?) tracker.kind.label,
                  view.label,
                  if (view == WidgetView.metric &&
                      !showCalculate &&
                      activeSource != null &&
                      aggregate != null)
                    activeSource.measureLabel(aggregate),
                ].join(' \u00b7 '),
              ),
            )
          else
            InkWell(
              onTap: _chooseSource,
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'What to track',
                  contentPadding: EdgeInsets.zero,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    spacing: 8,
                    children: [
                      TrackerGlyph(
                        (comparison ? activeSource : source)?.tracker?.icon ??
                            TrackerIcon.chartLine,
                        size: 20,
                      ),
                      Expanded(
                        child: Text(
                          comparison
                              ? primary == null
                                    ? 'Choose sources'
                                    : '${activeSource?.title ?? "Source unavailable"}${comparisonMetrics.length > 1 ? ' +${comparisonMetrics.length - 1} more' : ''}'
                              : source == null
                              ? 'Choose a source'
                              : [
                                  source!.title,
                                  if (source!.tracker case final tracker?)
                                    tracker.kind.label,
                                ].join(' · '),
                        ),
                      ),
                      const Icon(Icons.expand_more),
                    ],
                  ),
                ),
              ),
            ),
          if (!settings) ...[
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
                    for (final item in views)
                      SizedBox(
                        width: (box.maxWidth - 6 * (columns - 1)) / columns,
                        child: WidgetVisualizationChoice(
                          item,
                          item == selected,
                          (comparison ? activeSource : source)?.views.contains(
                                    item,
                                  ) !=
                                  true
                              ? null
                              : () => setState(() {
                                  if (view == WidgetView.comparison &&
                                      item != view) {
                                    source = activeSource ?? source;
                                    measure = primary?.measure;
                                  } else if (item == WidgetView.comparison &&
                                      source != null &&
                                      comparisonInitialized &&
                                      comparisonMetrics.firstOrNull?.sourceId !=
                                          source!.id) {
                                    final prior = comparisonMetrics
                                        .where(
                                          (row) => row.sourceId == source!.id,
                                        )
                                        .firstOrNull;
                                    comparisonMetrics.removeWhere(
                                      (row) => row.sourceId == source!.id,
                                    );
                                    comparisonMetrics.insert(
                                      0,
                                      prior ??
                                          (
                                            sourceId: source!.id,
                                            measure: source!
                                                .measures(WidgetView.comparison)
                                                .first,
                                          ),
                                    );
                                  }
                                  view = item;
                                  adjustment = null;
                                  if (!source!
                                      .measures(item)
                                      .contains(measure)) {
                                    measure = null;
                                  }
                                }),
                        ),
                      ),
                  ],
                );
              },
            ),
            Text(selected.hint, style: const TextStyle(color: secondary)),
            if (adjustment != null)
              Text(adjustment!, style: const TextStyle(color: secondary)),
          ],
          if (comparison) ..._comparisonFields(comparisonSources),
          if (legacyMeasure)
            const Text("Number of records \u00b7 legacy calculation"),
          if (showPeriod)
            analyticsField(
              'Time period',
              periodChoice,
              [
                ('follow', 'Use page period'),
                if (placementPeriod && widget.existing?.period != null)
                  ('inherit', 'Use widget period'),
                if (period == StatsPeriod.custom ||
                    initialPeriod == StatsPeriod.custom)
                  ('custom', StatsPeriod.custom.savedLabel),
                for (final item in StatsPeriod.standard)
                  (item.name, item.label),
              ],
              (value) => setState(() {
                periodChoice = value;
                if (value == 'inherit') custom = widget.existing?.range;
              }),
            ),
          if (showPeriod && period == null)
            const Text(
              'Follows the period and date selected in Statistics.',
              style: TextStyle(color: secondary),
            ),
          if (showPeriod && period == StatsPeriod.custom)
            Text(spanLabel(context, effectiveRange)),
          if (chart && groupings.length > 1)
            analyticsField('Group by', selectedGrouping, [
              for (final item in groupings) (item, item.label),
            ], (value) => setState(() => grouping = value)),
          if (selected == WidgetView.line && activeSource?.additive == true)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Running total'),
              value: runningTotal,
              onChanged: (value) => setState(() => runningTotal = value),
            ),
          if (showCalculate) ...[
            analyticsField('Calculate', aggregate, [
              for (final item in basicMeasures)
                (
                  item,
                  rawDaily &&
                          grouping != WidgetGrouping.auto &&
                          item.rawEquivalent
                      ? 'Recorded daily value'
                      : activeSource!.measureLabel(item),
                ),
            ], (value) => setState(() => measure = value)),
            if (aggregate != null)
              Text(
                _calculateDescription(
                  aggregate,
                  chart ? effectiveGroup : null,
                  rawDaily && grouping == WidgetGrouping.auto,
                ),
                style: const TextStyle(color: secondary),
              ),
          ],
          if (canCompare)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Compare with previous period'),
              value: metricComparison,
              onChanged: (value) => setState(() => metricComparison = value),
            ),
          if (canShowLimit)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show limit line'),
              subtitle: Text(
                effectiveGroup == WidgetGrouping.day
                    ? 'Uses the limit applicable to each date.'
                    : 'Average daily limit on matching dates.',
              ),
              value: showLimit,
              onChanged: (value) => setState(() => showLimit = value),
            )
          else if (limitChart && !cumulative)
            const Text(
              'The daily limit is comparable with daily values or averages.',
              style: TextStyle(color: secondary),
            ),
          if (canRoll)
            analyticsField('Moving average', rolling ?? 0, [
              (0, 'Off'),
              for (final days in [7, 30, 90]) (days, '$days days'),
            ], (value) => setState(() => rolling = value == 0 ? null : value)),
          if (compatible.isNotEmpty)
            analyticsField(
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
          if (comparison)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show relative change'),
              value: percentChange,
              onChanged: (value) => setState(() => percentChange = value),
            ),
          if (selected == WidgetView.distribution &&
              activeSource?.tracker?.kind != TrackerKind.rating)
            analyticsField('Number of intervals', bins ?? 0, [
              (0, 'Auto'),
              for (final n in [4, 8, 12, 16]) (n, '$n'),
            ], (value) => setState(() => bins = value == 0 ? null : value)),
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
          : 'Create';
      return AnalyticsDialog(
        title: widget.directPin
            ? 'Pin to Today'
            : widget.existing != null
            ? 'Widget settings'
            : 'New widget',
        width: wide ? 920 : 480,
        fullscreen: !OdinLayout.windows,
        content: analyticsEditorContent(wide, fields, preview),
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
                    placement:
                        placementPeriod && periodChoice != initialPeriodChoice
                        ? widget.placement!.withPeriod(
                            periodChoice == 'inherit' ? null : period,
                            periodChoice == 'custom' ? effectiveRange : null,
                            followPage:
                                periodChoice == 'follow' &&
                                widget.existing?.period != null,
                          )
                        : null,
                  )),
            child: Text(label),
          ),
        ],
      );
    },
  );
}

Future<List<ComparisonMetric>?> chooseAnalyticsSources(
  BuildContext context,
  Iterable<WidgetSource> sources, {
  String? selectedId,
  List<ComparisonMetric>? comparison,
}) {
  final multiple = comparison != null;
  final selected = [...?comparison];
  var search = '';
  return showDialog<List<ComparisonMetric>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final matching = sources.where((item) {
          final tracker = item.tracker;
          return tracker != null &&
              (!multiple || item.views.contains(WidgetView.comparison)) &&
              '${item.title} ${tracker.kind.label} ${tracker.archived == null ? '' : 'Archived'}'
                  .toLowerCase()
                  .contains(search);
        });
        return AnalyticsDialog(
          title: 'What to track',
          width: 460,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                decoration: const InputDecoration(
                  hintText: 'Search trackers',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (value) =>
                    update(() => search = value.trim().toLowerCase()),
              ),
              if (matching.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    search.isEmpty
                        ? 'No compatible trackers.'
                        : 'No matching trackers.',
                  ),
                ),
              for (final archived in [false, true]) ...[
                for (final item in matching.where(
                  (item) => (item.tracker!.archived != null) == archived,
                ))
                  if (multiple)
                    CheckboxListTile(
                      secondary: TrackerGlyph(
                        item.tracker?.icon ?? TrackerIcon.chartLine,
                      ),
                      title: Text(item.title),
                      subtitle: Text(_trackerSourceLabel(item.tracker!)),
                      value: selected.any((row) => row.sourceId == item.id),
                      onChanged: (checked) => update(() {
                        if (checked == true) {
                          selected.add((
                            sourceId: item.id,
                            measure: item.measures(WidgetView.comparison).first,
                          ));
                        } else {
                          selected.removeWhere(
                            (row) => row.sourceId == item.id,
                          );
                        }
                      }),
                    )
                  else
                    ListTile(
                      leading: TrackerGlyph(
                        item.tracker?.icon ?? TrackerIcon.chartLine,
                      ),
                      title: Text(item.title),
                      subtitle: Text(_trackerSourceLabel(item.tracker!)),
                      selected: selectedId == item.id,
                      onTap: () => Navigator.pop(context, [
                        (
                          sourceId: item.id,
                          measure: item.measures(WidgetView.metric).first,
                        ),
                      ]),
                    ),
              ],
            ],
          ),
          actions: [
            if (multiple)
              FilledButton(
                onPressed: selected.isEmpty
                    ? null
                    : () => Navigator.pop(context, selected),
                child: const Text('Confirm sources'),
              ),
          ],
        );
      },
    ),
  );
}

String _trackerSourceLabel(Tracker tracker) => tracker.archived == null
    ? tracker.kind.label
    : '${tracker.kind.label} · Archived';

Widget analyticsEditorContent(bool wide, Widget fields, Widget preview) => wide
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
        children: OdinLayout.windows ? [fields, preview] : [preview, fields],
      );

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
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 5),
              child: content,
            ),
          ),
          if (actions.isNotEmpty) ...[
            const Divider(height: 1, color: border),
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
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: border),
      ),
      child: SizedBox(width: width, child: body),
    );
  }
}

Widget analyticsField<T>(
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

Future<ChartPin?> chooseWidgetPin(
  BuildContext context,
  AnalyticsWidgetDefinition definition,
  Statistics stats, {
  ChartPin? existing,
}) {
  final isGoal = definition.view == WidgetView.goal;
  var period =
      existing?.period ??
      (definition.period == StatsPeriod.custom && !isGoal
          ? StatsPeriod.last30
          : definition.period ?? StatsPeriod.last30);
  final range = existing?.range ?? (isGoal ? definition.range : null);
  var width =
      existing?.width ??
      (definition.view == WidgetView.metric
          ? PanelWidth.single
          : PanelWidth.full);
  final widths = [
    if (definition.view == WidgetView.metric || width == PanelWidth.single)
      PanelWidth.single,
    if (OdinLayout.windows || width == PanelWidth.wide) PanelWidth.wide,
    PanelWidth.full,
  ];
  return showDialog<ChartPin>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AnalyticsDialog(
        title: existing == null ? 'Pin to Today' : 'Today placement',
        width: 360,
        content: Column(
          spacing: 12,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!isGoal)
              analyticsField('Time period', period, [
                if (period == StatsPeriod.custom) (period, period.savedLabel),
                for (final item in StatsPeriod.standard) (item, item.label),
              ], (next) => update(() => period = next)),
            if (isGoal)
              Text(
                definition.period == null
                    ? 'This legacy goal uses its saved pin period on Today.'
                    : 'Today uses the goal’s own time period.',
              ),
            Text(
              spanLabel(
                context,
                (isGoal ? definition.period ?? period : period).span(
                  stats.today,
                  stats.first,
                  stats.today,
                  isGoal && definition.period != null
                      ? definition.range
                      : range,
                ),
              ),
            ),
            analyticsField('Width', width, [
              for (final item in widths) (item, item.label),
            ], (next) => update(() => width = next)),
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
              existing?.copyWith(
                    width: width,
                    period: period,
                    range: period == StatsPeriod.custom ? range : null,
                  ) ??
                  ChartPin(
                    definitionId: definition.id,
                    platform: AnalyticsConfig.platformName(OdinLayout.windows),
                    period: period,
                    range: period == StatsPeriod.custom ? range : null,
                    width: width,
                    chart: ChartKind.line,
                  ),
            ),
            child: Text(existing == null ? 'Pin' : 'Save'),
          ),
        ],
      ),
    ),
  );
}
