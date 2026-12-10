import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';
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
  List<ComputedSource> computed = const [],
  Future<ComputedSource?> Function(ComputedSource?)? editCombined,
  Future<bool> Function(ComputedSource)? removeCombined,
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
    computed,
    editCombined,
    removeCombined,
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
    this.computed,
    this.editCombined,
    this.removeCombined,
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
  final List<ComputedSource> computed;
  final Future<ComputedSource?> Function(ComputedSource?)? editCombined;
  final Future<bool> Function(ComputedSource)? removeCombined;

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
  bool get goalEditor =>
      widget.existing?.view == WidgetView.goal ||
      widget.initialView == WidgetView.goal;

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
            : goalEditor
            ? 'custom'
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

  DateSpan get defaultGoalRange => (
    start: widget.stats.today,
    end: DateTime(widget.stats.today.year, widget.stats.today.month + 1, 0),
  );

  DateSpan effectiveRange(WidgetView? selected) =>
      custom ??
      (selected == WidgetView.goal ? defaultGoalRange : widget.follow);

  Future<void> _pickGoalDate(bool start, DateSpan range) async {
    final picked = await pickDay(
      context,
      start ? range.start : range.end,
      start ? 'Start date' : 'End date',
      earliest: start ? null : range.start,
    );
    if (!mounted || picked == null) return;
    setState(
      () => custom = start
          ? (start: picked, end: later(range.end, picked))
          : (start: range.start, end: picked),
    );
  }

  late WidgetGrouping grouping =
      widget.existing?.grouping ?? WidgetGrouping.auto;
  late bool upper = widget.existing?.upperLimit ?? false;
  late int? rolling = widget.existing?.rolling;
  late String? compareTrackerId = widget.existing?.compareTrackerId;
  late bool showLimit = widget.existing?.showLimit ?? false;
  late bool ring = widget.existing?.ring ?? false;
  late bool showPace = widget.existing?.showPace ?? false;
  late bool metricComparison = widget.existing?.metricComparison ?? false;
  late int? bins = widget.existing?.bins;
  late int historyRows = widget.existing?.historyRows ?? 5;
  late bool percentChange = widget.existing?.percentChange ?? false;
  late final comparisonMetrics = [...?widget.existing?.comparisonMetrics];
  String? adjustment;
  bool comparisonExpanded = false;
  String comparisonSearch = '';
  bool comparisonInitialized = false;
  bool get settings => widget.existing != null;
  bool get placementPeriod => widget.placement != null && !goalEditor;
  bool get todayPeriod => widget.todayPin != null && !goalEditor;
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

  void _toggleComparison(WidgetSource item) => setState(() {
    final index = comparisonMetrics.indexWhere(
      (row) => row.sourceId == item.id,
    );
    if (index >= 0) {
      comparisonMetrics.removeAt(index);
    } else {
      comparisonMetrics.add((
        sourceId: item.id,
        measure: item.measures(WidgetView.comparison).first,
      ));
    }
  });

  List<Widget> _comparisonFields(Map<String, WidgetSource> available) {
    final groups = <String, List<WidgetSource>>{};
    for (final item in available.values) {
      final group = item.computed == null
          ? _sourceGroup(item)
          : 'Combined sources';
      if ('${item.title} $group'.toLowerCase().contains(comparisonSearch)) {
        (groups[group] ??= []).add(item);
      }
    }
    return [
      ExpansionTile(
        initiallyExpanded: comparisonExpanded,
        onExpansionChanged: (expanded) =>
            setState(() => comparisonExpanded = expanded),
        tilePadding: EdgeInsets.zero,
        title: const Text('What to track'),
        subtitle: Text('${comparisonMetrics.length} selected'),
        children: [
          TextField(
            decoration: const InputDecoration(
              hintText: 'Search sources',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (value) =>
                setState(() => comparisonSearch = value.trim().toLowerCase()),
          ),
          for (final section in groups.entries) ...[
            ListTile(title: Text(section.key)),
            for (final item in section.value)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item.title),
                subtitle: Text(item.tracker?.kind.label ?? section.key),
                value: comparisonMetrics.any((row) => row.sourceId == item.id),
                onChanged: (_) => _toggleComparison(item),
              ),
          ],
        ],
      ),
      for (final (index, row) in comparisonMetrics.indexed)
        Row(
          spacing: 8,
          children: [
            TrackerGlyph(
              available[row.sourceId]?.tracker?.icon ?? TrackerIcon.chartLine,
              size: 18,
            ),
            Expanded(
              child: Text(
                available[row.sourceId]?.title ?? 'Source unavailable',
              ),
            ),
            if (available[row.sourceId] case final item?)
              if (item.measures(WidgetView.comparison).length > 1)
                Expanded(
                  child: _field(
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
            IconButton(
              tooltip: 'Remove ${available[row.sourceId]?.title ?? 'source'}',
              icon: const Icon(Icons.close),
              onPressed: () =>
                  setState(() => comparisonMetrics.removeAt(index)),
            ),
          ],
        ),
    ];
  }

  bool alsoPin = false;
  late final title = TextEditingController(text: widget.existing?.title ?? '');
  late final originalTarget = widget.existing?.goal;
  late final originalDuration =
      widget.existing != null &&
      source?.isDuration(widget.existing!.measure) == true;
  late final originalTargetText = originalTarget == null
      ? ''
      : (originalDuration ? originalTarget! / 60 : originalTarget!).toString();
  late final target = TextEditingController(text: originalTargetText);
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
  });

  String _sourceGroup(WidgetSource item) => switch (item.general) {
    GeneralSource.taskRate || GeneralSource.tasks => 'Tasks',
    GeneralSource.habitRate => 'Habits',
    _ when item.general != null => 'Daily performance',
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
          for (final item in sources.where((item) => item.computed == null)) {
            final group = _sourceGroup(item);
            if ((!goalEditor || item.views.contains(WidgetView.goal)) &&
                '${item.title} $group'.toLowerCase().contains(search)) {
              (sections[group] ??= []).add(item);
            }
          }
          final combined = computed.where(
            (item) =>
                '${item.title} Combined sources'.toLowerCase().contains(search),
          );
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
                if (combined.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      'Combined sources',
                      style: TextStyle(color: secondary),
                    ),
                  ),
                  for (final item in combined)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const TrackerGlyph(TrackerIcon.sigma),
                      title: Text(item.title),
                      subtitle: item.operands(widget.stats) == null
                          ? const Text('Source trackers unavailable')
                          : Text(item.operation.label),
                      onTap: item.operands(widget.stats) == null
                          ? null
                          : () => Navigator.pop(
                              context,
                              sources.firstWhere(
                                (source) => source.id == item.sourceId,
                              ),
                            ),
                      trailing: PopupMenuButton<bool>(
                        tooltip: 'Manage ${item.title}',
                        itemBuilder: (_) => [
                          if (widget.editCombined != null)
                            const PopupMenuItem(
                              value: true,
                              child: Text('Edit combined source'),
                            ),
                          if (widget.removeCombined != null)
                            const PopupMenuItem(
                              value: false,
                              child: Text('Remove combined source'),
                            ),
                        ],
                        onSelected: (edit) async {
                          if (edit) {
                            final result = await widget.editCombined!(item);
                            if (!mounted || result == null) return;
                            setState(() {
                              computed[computed.indexWhere(
                                    (candidate) => candidate.id == item.id,
                                  )] =
                                  result;
                              if (source?.id == item.sourceId) {
                                source = sources
                                    .where(
                                      (candidate) =>
                                          candidate.id == result.sourceId,
                                    )
                                    .firstOrNull;
                              }
                            });
                          } else {
                            final removed = await widget.removeCombined!(item);
                            if (!mounted || !removed) return;
                            setState(() {
                              computed.removeWhere(
                                (candidate) => candidate.id == item.id,
                              );
                              if (source?.id == item.sourceId) source = null;
                            });
                          }
                          if (context.mounted) update(() {});
                        },
                      ),
                    ),
                ],
                if (sections.isEmpty && combined.isEmpty)
                  const Text('No matching sources.'),
              ],
            ),
            actions: [
              if (widget.editCombined != null)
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
      final result = await widget.editCombined!(null);
      if (!mounted || result == null) return;
      computed.add(result);
      if (result.operands(widget.stats) case (final left, _)) {
        _selectSource(WidgetSource.fromComputed(result, left.unit));
      }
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
          (!settings ||
              view.trend ||
              view == WidgetView.comparison ||
              goalEditor);
      final allowed = [
        for (final item in [
          WidgetView.metric,
          WidgetView.line,
          WidgetView.bar,
          WidgetView.cumulative,
          WidgetView.board,
          WidgetView.heatmap,
          WidgetView.distribution,
          WidgetView.comparison,
          WidgetView.history,
          WidgetView.journal,
          WidgetView.goal,
        ])
          if ((source?.views.contains(item) ?? false) &&
              (goalEditor ? item == WidgetView.goal : item != WidgetView.goal))
            item,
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
      final selected = settings || comparison || allowed.contains(view)
          ? view
          : allowed.firstOrNull;
      final measures = selected == null || activeSource == null
          ? const <WidgetMeasure>[]
          : activeSource.measures(selected);
      final requested = comparison ? primary?.measure : measure;
      final aggregate = measures.contains(requested)
          ? requested
          : measures.firstOrNull;
      final isDuration =
          aggregate != null && activeSource!.isDuration(aggregate);
      final parsedTarget = double.tryParse(target.text);
      final goal =
          target.text == originalTargetText && isDuration == originalDuration
          ? originalTarget
          : isDuration && parsedTarget != null
          ? parsedTarget * 60
          : parsedTarget;
      final needsGoal = selected == WidgetView.goal;
      final chart = selected?.trend == true;
      final compatible = chart && activeSource != null
          ? widget.stats.facts.trackers.trackers
                .where(activeSource.compatibleSeries)
                .toList()
          : const <Tracker>[];
      final compare = compatible
          .where((item) => item.id == compareTrackerId)
          .firstOrNull;
      final history =
          selected == WidgetView.history || selected == WidgetView.journal;
      final editable = selected != null && aggregate != null;
      final valid =
          editable &&
          (!comparison ||
              comparisonMetrics.every(
                (row) => comparisonSources.containsKey(row.sourceId),
              )) &&
          (!needsGoal || goal != null && goal.isFinite && goal > 0);
      final previewRange =
          period?.span(
            widget.stats.today,
            widget.stats.first,
            widget.stats.today,
            effectiveRange(selected),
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
      final canShowLimit =
          limitChart &&
          aggregate != null &&
          limitLineCompatible(selected!, aggregate, effectiveGroup);
      final canRoll =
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
      final basicMeasures = [
        for (final option in measures)
          if (!(rawDaily &&
              grouping != WidgetGrouping.auto &&
              option.rawEquivalent))
            option,
      ];
      if (rawDaily &&
          grouping != WidgetGrouping.auto &&
          measures.any((item) => item.rawEquivalent)) {
        basicMeasures.insert(
          0,
          aggregate?.rawEquivalent == true
              ? aggregate!
              : measures.firstWhere((item) => item.rawEquivalent),
        );
      }
      final showCalculate =
          !comparison &&
          !history &&
          selected != WidgetView.distribution &&
          selected != WidgetView.board &&
          selected != WidgetView.heatmap &&
          !(settings &&
              (needsGoal ||
                  selected == WidgetView.metric &&
                      widget.existing?.presetKey != null &&
                      widget.fixedPresetCalculation)) &&
          basicMeasures.length > 1;
      AnalyticsWidgetDefinition definition(String? id) =>
          AnalyticsWidgetDefinition(
            id: id,
            sourceId: activeSource!.id,
            presetKey: widget.fixedPresetCalculation
                ? widget.existing?.presetKey
                : null,
            view: selected!,
            measure: aggregate!,
            title: title.text.trim(),
            period: id != previewId && (placementPeriod || todayPeriod)
                ? widget.existing?.period
                : period,
            range: id != previewId && (placementPeriod || todayPeriod)
                ? widget.existing?.range
                : period == StatsPeriod.custom
                ? effectiveRange(selected)
                : null,
            grouping: selected.trend ? selectedGrouping : WidgetGrouping.auto,
            rolling: selected == WidgetView.line ? rolling : null,
            goal: needsGoal && goal != null && goal.isFinite && goal > 0
                ? goal
                : null,
            upperLimit: needsGoal && upper,
            compareTrackerId: compare?.id,
            showLimit: limitChart && showLimit,
            ring: needsGoal && ring,
            showPace: needsGoal && showPace,
            metricComparison:
                selected == WidgetView.metric &&
                !aggregate.streak &&
                metricComparison,
            bins: selected == WidgetView.distribution ? bins : null,
            comparisonMetrics: comparison
                ? comparisonMetrics.skip(1).toList()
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
              effectivePeriod,
              computed: computed,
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
          if (comparison)
            ..._comparisonFields(comparisonSources)
          else if (settings)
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
                  if ((view == WidgetView.goal ||
                          view == WidgetView.metric && !showCalculate) &&
                      activeSource != null &&
                      aggregate != null)
                    activeSource.measureLabel(aggregate),
                ].join(' \u00b7 '),
              ),
            )
          else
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
                                ].join(' · '),
                        ),
                      ),
                      const Icon(Icons.expand_more),
                    ],
                  ),
                ),
              ),
            ),
          if (!settings && allowed.isNotEmpty) ...[
            if (!goalEditor) ...[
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
                              if (view == WidgetView.comparison &&
                                  item != view) {
                                comparisonMetrics.clear();
                                comparisonInitialized = false;
                              }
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
            ],
            if (adjustment != null)
              Text(adjustment!, style: const TextStyle(color: secondary)),
          ],
          if (settings) _titleField(),
          if (needsGoal) ...[
            TextField(
              controller: target,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText:
                    'Target (${isDuration ? 'hours' : source!.unit(aggregate!)})',
                errorText:
                    target.text.isNotEmpty &&
                        (goal == null || !goal.isFinite || goal <= 0)
                    ? 'Enter a positive number.'
                    : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            _field('Direction', upper, [
              (false, 'Reach target'),
              (true, 'Stay within limit'),
            ], (value) => setState(() => upper = value)),
          ],
          if (showPeriod)
            _field(
              'Time period',
              periodChoice,
              [
                if (!goalEditor || period == null)
                  (
                    'follow',
                    goalEditor ? 'Use page period (legacy)' : 'Use page period',
                  ),
                if (placementPeriod && widget.existing?.period != null)
                  ('inherit', 'Use widget period'),
                if (goalEditor ||
                    period == StatsPeriod.custom ||
                    initialPeriod == StatsPeriod.custom)
                  (
                    'custom',
                    goalEditor ? 'Fixed dates' : StatsPeriod.custom.savedLabel,
                  ),
                for (final item in StatsPeriod.standard)
                  if (!goalEditor ||
                      item != StatsPeriod.all ||
                      period == StatsPeriod.all)
                    (item.name, item.label),
              ],
              (value) => setState(() {
                periodChoice = value;
                if (value == 'inherit') custom = widget.existing?.range;
              }),
            ),
          if (showPeriod && period == null)
            const Text(
              'Follows the period and date selected in Insights.',
              style: TextStyle(color: secondary),
            ),
          if (showPeriod && period == StatsPeriod.custom && !goalEditor)
            Text(spanLabel(context, effectiveRange(selected))),
          if (period == StatsPeriod.custom && goalEditor)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final start in [true, false])
                  OutlinedButton.icon(
                    onPressed: () =>
                        _pickGoalDate(start, effectiveRange(selected)),
                    icon: const Icon(Icons.calendar_today, size: 16),
                    label: Text(
                      '${start ? 'Start date' : 'End date'} · ${spanLabel(context, (start: start ? effectiveRange(selected).start : effectiveRange(selected).end, end: start ? effectiveRange(selected).start : effectiveRange(selected).end))}',
                    ),
                  ),
              ],
            ),
          if (needsGoal)
            _field('Display', ring, [
              (false, 'Progress bar'),
              (true, 'Progress ring'),
            ], (value) => setState(() => ring = value)),
          if (chart && groupings.length > 1)
            _field('Group by', selectedGrouping, [
              for (final item in groupings) (item, item.label),
            ], (value) => setState(() => grouping = value)),
          if (showCalculate) ...[
            _field('Calculate', aggregate, [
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
          if (needsGoal && !upper && activeSource!.supportsPace(aggregate!))
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show pace'),
              value: showPace,
              onChanged: (value) => setState(() => showPace = value),
            ),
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
          else if (limitChart)
            const Text(
              'The daily limit is comparable with daily values or averages.',
              style: TextStyle(color: secondary),
            ),
          if (canRoll)
            _field('Moving average', rolling ?? 0, [
              (0, 'Off'),
              for (final days in [7, 30, 90]) (days, '$days days'),
            ], (value) => setState(() => rolling = value == 0 ? null : value)),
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
          if (comparison)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show relative change'),
              value: percentChange,
              onChanged: (value) => setState(() => percentChange = value),
            ),
          if (history)
            _field('Visible records', historyRows, [
              for (final rows in [3, 5, 10]) (rows, '$rows'),
            ], (value) => setState(() => historyRows = value)),
          if (selected == WidgetView.distribution &&
              activeSource?.tracker?.kind != TrackerKind.rating)
            _field('Number of intervals', bins ?? 0, [
              (0, 'Auto'),
              for (final n in [4, 8, 12, 16]) (n, '$n'),
            ], (value) => setState(() => bins = value == 0 ? null : value)),
          if (!settings) _titleField(),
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
          : goalEditor
          ? 'Create goal'
          : 'Create widget';
      return AnalyticsDialog(
        title: widget.directPin
            ? 'Pin to Today'
            : widget.existing != null
            ? (goalEditor ? 'Goal settings' : 'Widget settings')
            : (goalEditor ? 'Create goal' : 'Create widget'),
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
                children: OdinLayout.windows
                    ? [fields, preview]
                    : [preview, fields],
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
                    placement:
                        placementPeriod && periodChoice != initialPeriodChoice
                        ? widget.placement!.withPeriod(
                            periodChoice == 'inherit' ? null : period,
                            periodChoice == 'custom'
                                ? effectiveRange(selected)
                                : null,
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
              _field('Time period', period, [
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
            _field('Width', width, [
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
