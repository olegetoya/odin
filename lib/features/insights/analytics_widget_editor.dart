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
  ChartPin? pin,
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
  bool fromToday = false,
  bool fixedPresetCalculation = true,
  bool directPin = false,
  Future<void> Function(WidgetEdit)? persist,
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
    fromToday,
    fixedPresetCalculation,
    directPin,
    persist,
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
    this.fromToday,
    this.fixedPresetCalculation,
    this.directPin,
    this.persist,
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
  final bool fromToday;
  final bool fixedPresetCalculation;
  final bool directPin;
  final Future<void> Function(WidgetEdit)? persist;

  @override
  State<_WidgetEditor> createState() => _WidgetEditorState();
}

class _WidgetEditorState extends State<_WidgetEditor>
    with EditorSubmission<_WidgetEditor> {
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
  bool get todayPeriod => widget.fromToday;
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
              style: TextStyle(color: context.odin.secondary),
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

  late bool alsoPin = widget.todayPin != null || widget.directPin;
  late StatsPeriod? pinPeriod = widget.todayPin?.period;
  late PanelWidth? pinWidth = widget.todayPin?.width;

  ChartPin _pin(AnalyticsWidgetDefinition definition) {
    final pin =
        widget.todayPin ?? ChartPin.forWidget(definition, OdinLayout.windows);
    return pin.copyWith(
      period: pinPeriod ?? pin.period,
      width: pinWidth ?? pin.width,
      definitionId: definition.id,
    );
  }

  late final title = TextEditingController(text: widget.existing?.title ?? '');
  final previewId = 'preview';

  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  bool _supports(WidgetSource item, WidgetView view) =>
      item.views.contains(view) ||
      (view == WidgetView.board &&
          item.supportsActivityBoard &&
          (widget.directPin && widget.initialView == WidgetView.board ||
              widget.existing?.view == WidgetView.board));

  void _selectSource(WidgetSource next) => setState(() {
    source = next;
    adjustment = null;
    if (!_supports(next, view)) {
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
    textCapitalization: TextCapitalization.sentences,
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
          activeSource?.tracker?.kind.threshold == true;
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

      final preview = editable
          ? AnalyticsWidgetCard(
              definition(previewId),
              widget.stats,
              definition(previewId).resolve(widget.stats, widget.follow),
              effectivePeriod,
              previewOutline: OdinLayout.windows
                  ? null
                  : Theme.of(context).colorScheme.primary,
            )
          : Text(
              comparison
                  ? 'Select at least one source.'
                  : 'Choose an available data source.',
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
                          activeSource == null || !_supports(activeSource, item)
                              ? null
                              : () => setState(() {
                                  if (view == WidgetView.comparison &&
                                      item != view) {
                                    source = activeSource;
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
            Text(
              selected.hint,
              style: TextStyle(color: context.odin.secondary),
            ),
            if (adjustment != null)
              Text(
                adjustment!,
                style: TextStyle(color: context.odin.secondary),
              ),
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
            Text(
              'Follows the period and date selected in Statistics.',
              style: TextStyle(color: context.odin.secondary),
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
                style: TextStyle(color: context.odin.secondary),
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
              title: Text(
                'Show ${activeSource!.tracker!.kind.label.toLowerCase()} line',
              ),
              subtitle: Text(
                effectiveGroup == WidgetGrouping.day
                    ? 'Uses the ${activeSource.tracker!.kind.label.toLowerCase()} applicable to each date.'
                    : 'Average daily ${activeSource.tracker!.kind.label.toLowerCase()} on matching dates.',
              ),
              value: showLimit,
              onChanged: (value) => setState(() => showLimit = value),
            )
          else if (limitChart && !cumulative)
            Text(
              'The daily ${activeSource!.tracker!.kind.label.toLowerCase()} is comparable with daily values or averages.',
              style: TextStyle(color: context.odin.secondary),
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
          if (!widget.directPin)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Pin to Today'),
              value: alsoPin,
              onChanged: (checked) =>
                  setState(() => alsoPin = checked ?? false),
            ),
          if (alsoPin && editable) ...[
            analyticsField(
              'Today period',
              pinPeriod ?? _pin(definition(widget.existing?.id)).period,
              [
                if (pinPeriod == StatsPeriod.custom)
                  (StatsPeriod.custom, StatsPeriod.custom.savedLabel),
                for (final item in StatsPeriod.standard) (item, item.label),
              ],
              (value) => setState(() => pinPeriod = value),
            ),
            analyticsField(
              'Today width',
              pinWidth ?? _pin(definition(widget.existing?.id)).width,
              [
                if (selected == WidgetView.metric ||
                    pinWidth == PanelWidth.single)
                  (PanelWidth.single, PanelWidth.single.label),
                if (OdinLayout.windows || pinWidth == PanelWidth.wide)
                  (PanelWidth.wide, PanelWidth.wide.label),
                (PanelWidth.full, PanelWidth.full.label),
              ],
              (value) => setState(() => pinWidth = value),
            ),
          ],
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
            ? 'Edit widget'
            : 'New statistic',
        width: wide ? 920 : 480,
        fullscreen: !OdinLayout.windows,
        content: OdinLayout.windows
            ? analyticsEditorContent(wide, fields, preview)
            : fields,
        mobilePreview: OdinLayout.windows ? null : preview,
        saving: submitting,
        saveError: submissionError,
        actions: [
          TextButton(
            onPressed: submitting ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: !valid || submitting
                ? null
                : () {
                    final saved = definition(widget.existing?.id);
                    submitEdit<WidgetEdit>((
                      definition: saved,
                      pin: alsoPin ? _pin(saved) : null,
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
                    ), widget.persist);
                  },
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

Widget analyticsEditorContent(bool wide, Widget fields, Widget preview) {
  final labeledPreview = Column(
    spacing: 8,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [const Text('Live preview'), preview],
  );
  return wide
      ? Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 20,
          children: [
            Expanded(flex: 4, child: fields),
            Expanded(flex: 6, child: labeledPreview),
          ],
        )
      : Column(
          spacing: 20,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [fields, labeledPreview],
        );
}

class _MobilePreview extends StatefulWidget {
  const _MobilePreview(
    this.card, {
    required this.keyboard,
    required this.maxHeight,
  });
  final Widget card;
  final bool keyboard;
  final double maxHeight;

  @override
  State<_MobilePreview> createState() => _MobilePreviewState();
}

class _MobilePreviewState extends State<_MobilePreview> {
  bool preferredExpanded = false;
  double dragDistance = 0;

  void collapse() {
    if (preferredExpanded) setState(() => preferredExpanded = false);
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final expanded = !widget.keyboard && preferredExpanded;
    final body = expanded
        ? ConstrainedBox(
            key: const ValueKey('editor-preview-viewport'),
            constraints: BoxConstraints(maxHeight: widget.maxHeight),
            child: NotificationListener<ScrollNotification>(
              onNotification: (notice) {
                if (notice is ScrollStartNotification) dragDistance = 0;
                if (notice is OverscrollNotification &&
                    notice.dragDetails != null &&
                    notice.overscroll < 0) {
                  dragDistance -= notice.overscroll;
                  if (dragDistance > 24) collapse();
                }
                return false;
              },
              child: SingleChildScrollView(
                primary: false,
                physics: const ClampingScrollPhysics(),
                child: IgnorePointer(child: widget.card),
              ),
            ),
          )
        : const SizedBox.shrink();
    return GestureDetector(
      excludeFromSemantics: true,
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: expanded ? (_) => dragDistance = 0 : null,
      onVerticalDragUpdate: expanded
          ? (event) => dragDistance += event.delta.dy
          : null,
      onVerticalDragEnd: expanded
          ? (_) {
              if (dragDistance > 24) collapse();
            }
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 1, color: context.odin.border),
          Semantics(
            expanded: expanded,
            child: InkWell(
              onTap: () {
                if (widget.keyboard) {
                  FocusManager.instance.primaryFocus?.unfocus();
                }
                setState(() => preferredExpanded = !expanded);
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  spacing: 8,
                  children: [
                    Icon(Icons.visibility_outlined, size: 20, color: accent),
                    Expanded(
                      child: Text(
                        'Live preview',
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                      color: context.odin.secondary,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!widget.keyboard)
            if (MediaQuery.disableAnimationsOf(context))
              body
            else
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                alignment: Alignment.topCenter,
                curve: Curves.easeInOut,
                child: body,
              ),
        ],
      ),
    );
  }
}

mixin EditorSubmission<W extends StatefulWidget> on State<W> {
  bool submitting = false;
  String? submissionError;

  Future<void> submitEdit<T>(T edit, Future<void> Function(T)? persist) async {
    if (persist == null) {
      Navigator.pop(context, edit);
      return;
    }
    if (submitting) return;
    setState(() {
      submitting = true;
      submissionError = null;
    });
    try {
      await persist(edit);
    } catch (_) {
      if (mounted) {
        setState(() {
          submitting = false;
          submissionError = 'Could not save your changes. Try again.';
        });
      }
      return;
    }
    if (mounted) Navigator.pop(context, edit);
  }
}

class AnalyticsDialog extends StatelessWidget {
  const AnalyticsDialog({
    required this.title,
    required this.width,
    required this.content,
    required this.actions,
    this.fullscreen = false,
    this.mobilePreview,
    this.saving = false,
    this.saveError,
    super.key,
  });

  final String title;
  final double width;
  final Widget content;
  final List<Widget> actions;
  final bool fullscreen;
  final Widget? mobilePreview;
  final bool saving;
  final String? saveError;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final body = LayoutBuilder(
      builder: (context, box) => Padding(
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
                  onPressed: saving ? null : () => Navigator.pop(context),
                ),
              ],
            ),
            Flexible(
              fit: fullscreen ? FlexFit.tight : FlexFit.loose,
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(top: 5),
                child: IgnorePointer(ignoring: saving, child: content),
              ),
            ),
            if (saveError case final error?)
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (mobilePreview case final preview?)
              _MobilePreview(
                preview,
                keyboard: keyboard,
                maxHeight: box.maxHeight * .54,
              ),
            if (actions.isNotEmpty) ...[
              if (mobilePreview == null)
                Divider(height: 1, color: context.odin.border),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: actions,
              ),
            ],
          ],
        ),
      ),
    );
    if (fullscreen) {
      return PopScope(
        canPop: !saving,
        child: Dialog.fullscreen(child: SafeArea(child: body)),
      );
    }
    return PopScope(
      canPop: !saving,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: context.odin.border),
        ),
        child: SizedBox(width: width, child: body),
      ),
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
