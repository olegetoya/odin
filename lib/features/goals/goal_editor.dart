import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';
import '../../app/adaptive_card_layout.dart'
    show CardFamily, CardKind, LayoutCard, LayoutCardControls, LayoutPolicy;
import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../core/record_id.dart';
import '../insights/analytics_widget.dart';
import '../insights/analytics_widget_editor.dart';
import '../insights/statistics.dart';
import '../trackers/tracker.dart';
import '../trackers/tracker_icon_picker.dart';
import 'goal.dart';
import 'goal_repository.dart';
import '../insights/analytics_config.dart';
import '../today/dashboard_layout.dart';
import 'goal_card.dart';

typedef GoalEdit = ({Goal goal, bool today, ChartPin? placement});

Future<GoalEdit?> editGoal(
  BuildContext context,
  Statistics stats, {
  Goal? existing,
  WidgetSource? source,
  WidgetMeasure? measure,
  ChartPin? todayPin,
  PanelWidth placementWidth = PanelWidth.full,
  Future<void> Function(GoalEdit)? persist,
}) => showDialog<GoalEdit>(
  context: context,
  builder: (_) => _GoalEditor(
    stats,
    existing,
    source,
    measure,
    todayPin,
    placementWidth,
    persist,
  ),
);

Future<void> editLinkedGoal(
  BuildContext context,
  GoalRepository repository,
  Statistics stats,
  Goal goal, {
  required DateTime now,
}) async {
  final windows = OdinLayout.windows;
  final config = AnalyticsConfig(repository.db);
  final pin = await config.pinFor(goal.id, windows);
  if (!context.mounted || goal.archived) return;
  final result = await editGoal(
    context,
    stats,
    existing: goal,
    todayPin: pin,
    placementWidth: pin?.width ?? PanelWidth.full,
  );
  if (result != null) {
    await repository.save(
      result.goal,
      windows: windows,
      todayPin: result.today,
      todayPlacement: result.placement,
      requireExisting: true,
    );
    await repository.reconcile(stats, now);
  }
}

class _GoalEditor extends StatefulWidget {
  const _GoalEditor(
    this.stats,
    this.existing,
    this.templateSource,
    this.templateMeasure,
    this.todayPin,
    this.placementWidth,
    this.persist,
  );
  final Statistics stats;
  final Goal? existing;
  final WidgetSource? templateSource;
  final WidgetMeasure? templateMeasure;
  final ChartPin? todayPin;
  final PanelWidth placementWidth;
  final Future<void> Function(GoalEdit)? persist;

  @override
  State<_GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends State<_GoalEditor>
    with EditorSubmission<_GoalEditor> {
  late final sources = [
    for (final tracker in widget.stats.facts.trackers.trackers)
      if (goalTemplates(WidgetSource.tracker(tracker)).isNotEmpty)
        WidgetSource.tracker(tracker),
  ];
  late WidgetSource? source = widget.existing == null
      ? widget.templateSource
      : resolveWidgetSource(widget.stats, widget.existing!.sourceId);
  late WidgetMeasure? measure =
      widget.existing?.measure ?? widget.templateMeasure;
  late final title = TextEditingController(text: widget.existing?.title);
  late final target = TextEditingController(
    text: widget.existing == null
        ? null
        : (source?.isDuration(widget.existing!.measure) == true
                  ? widget.existing!.target / 60
                  : widget.existing!.target)
              .toString(),
  );
  bool get template =>
      widget.existing == null &&
      widget.templateSource != null &&
      widget.templateMeasure != null;

  late DateTime? start =
      widget.existing?.start ?? (template ? widget.stats.today : null);
  late DateTime? end = widget.existing?.end;
  late bool upper =
      widget.existing?.upper ??
      (source?.tracker?.kind == TrackerKind.limit &&
          measure != null &&
          goalAllowsUpper(source!, measure!));
  late bool ring = widget.existing?.ring ?? false;
  late GoalPeriod period = widget.existing?.period ?? GoalPeriod.month;
  late bool todayPin = widget.todayPin != null;
  late PanelWidth pinWidth = widget.todayPin?.width ?? PanelWidth.wide;

  @override
  void dispose() {
    title.dispose();
    target.dispose();
    super.dispose();
  }

  Future<void> _chooseSource() async {
    final result = await chooseAnalyticsSources(
      context,
      sources,
      selectedId: source?.id,
    );
    if (!mounted || result == null) return;
    final next = sources.firstWhere(
      (item) => item.id == result.single.sourceId,
    );
    if (source?.id == next.id) return;
    setState(() {
      source = next;
      measure = goalTemplates(next).first.measure;
      upper =
          next.tracker?.kind == TrackerKind.limit &&
          goalAllowsUpper(next, measure!);
      target.clear();
    });
  }

  Future<void> _date(bool beginning) async {
    final minimum = beginning ? null : start;
    final initial = (beginning ? start : end) ?? minimum ?? widget.stats.today;
    final picked = await pickDay(
      context,
      initial,
      beginning ? 'Start date' : 'End date',
      earliest: minimum,
    );
    if (!mounted || picked == null) return;
    setState(() {
      if (beginning) {
        start = picked;
      } else {
        end = picked;
      }
    });
  }

  double? _parseTarget(bool duration) {
    final text = target.text.trim().replaceAll(',', '.');
    if (!duration || !text.contains(':')) return double.tryParse(text);
    final parts = text.split(':');
    if (parts.length != 2) return null;
    final hours = int.tryParse(parts.first);
    final minutes = int.tryParse(parts.last);
    if (hours == null ||
        hours < 0 ||
        minutes == null ||
        minutes < 0 ||
        minutes > 59) {
      return null;
    }
    return hours + minutes / 60;
  }

  Widget _displayTile(bool choice) {
    final selected = ring == choice;
    final accent = Theme.of(context).colorScheme.primary;
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        onPressed: () => setState(() => ring = choice),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 64),
          padding: const EdgeInsets.all(8),
          foregroundColor: selected ? accent : context.odin.secondary,
          backgroundColor: selected
              ? context.odin.raised
              : context.odin.surface,
          side: BorderSide(color: selected ? accent : context.odin.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Icon(
              choice ? Icons.circle_outlined : Icons.horizontal_rule,
              size: 22,
            ),
            Text(
              choice ? 'Progress ring' : 'Progress bar',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _preview(Goal goal) {
    final media = MediaQuery.of(context);
    final desktopFrame = media.size.width >= OdinLayout.sidebarBreakpoint;
    final workspaceWidth = math.min(
      OdinLayout.workspaceMaxWidth,
      media.size.width -
          media.padding.horizontal -
          (desktopFrame
              ? OdinLayout.sidebarWidth + 2 * OdinLayout.desktopInset
              : 2 * OdinLayout.compactInset),
    );
    final policy = LayoutPolicy(
      workspaceWidth,
      OdinLayout.windows,
      media.textScaler.scale(14) / 14,
    );
    final card = LayoutCard(
      id: (kind: CardKind.goal, value: goal.id),
      title: goal.title,
      family: CardFamily.goal,
      child: LayoutCardControls(
        editing: false,
        controls: null,
        actionWidth: LayoutCard.defaultActionWidth,
        child: GoalCard(
          goal,
          widget.stats,
          previewOutline: OdinLayout.windows
              ? null
              : Theme.of(context).colorScheme.primary,
          actions: const ExcludeSemantics(
            child: IconButton(onPressed: null, icon: Icon(Icons.more_vert)),
          ),
        ),
      ),
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.topStart,
      child: SizedBox(
        width: policy.effective(card, widget.placementWidth),
        child: card.child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = OdinLayout.windows && box.maxWidth >= 820;
      final item = source;
      final options = item == null
          ? const <GoalTemplate>[]
          : goalTemplates(item);
      final calculation = options.any((option) => option.measure == measure)
          ? measure
          : null;
      final duration = calculation != null && item!.isDuration(calculation);
      final entered = _parseTarget(duration);
      final unchanged =
          widget.existing != null &&
          item?.id == widget.existing!.sourceId &&
          calculation == widget.existing!.measure &&
          entered ==
              (duration
                  ? widget.existing!.target / 60
                  : widget.existing!.target);
      final amount = unchanged
          ? widget.existing!.target
          : entered == null
          ? null
          : duration
          ? entered * 60
          : entered;
      final valid =
          calculation != null && validGoalTarget(item!, calculation, amount);
      final badDates = start != null && end != null && end!.isBefore(start!);
      final id = widget.existing?.id;
      final allowUpper =
          calculation != null && goalAllowsUpper(item!, calculation);
      final sample = !valid || start == null || badDates
          ? null
          : Goal(
              id: id ?? 'preview',
              sourceId: item.id,
              measure: calculation,
              target: amount!,
              start: start!,
              end: end,
              title: title.text.trim(),
              upper: allowUpper && upper,
              period: period,
              ring: ring,
              achievedAt: widget.existing?.achievedAt,
            );
      final maintenance =
          end == null &&
          calculation != null &&
          !Goal.completesEarly(calculation, upper: allowUpper && upper);
      final unit = calculation == null
          ? ''
          : duration
          ? 'hours'
          : item!.unit(calculation);
      final dates = MaterialLocalizations.of(context);
      final fields = Column(
        spacing: 12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: title,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Goal title (optional)',
            ),
          ),
          if (!template)
            InkWell(
              onTap: _chooseSource,
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'What to track'),
                child: Row(
                  spacing: 8,
                  children: [
                    TrackerGlyph(
                      item?.tracker?.icon ?? TrackerIcon.chartLine,
                      size: 20,
                    ),
                    Expanded(child: Text(item?.title ?? 'Choose a source')),
                    const Icon(Icons.expand_more),
                  ],
                ),
              ),
            ),
          if (!template && options.isNotEmpty)
            analyticsField(
              'Calculate',
              calculation,
              [for (final option in options) (option.measure, option.label)],
              (value) => setState(() {
                if (measure == value) return;
                measure = value;
                upper =
                    item!.tracker?.kind == TrackerKind.limit &&
                    goalAllowsUpper(item, value);
                target.clear();
              }),
            ),
          if (!template && calculation == WidgetMeasure.average)
            Text(
              'Average uses recorded values.',
              style: TextStyle(color: context.odin.secondary),
            ),
          if (!template && calculation?.streak == true)
            Text(
              'Measures the longest streak inside the goal dates.',
              style: TextStyle(color: context.odin.secondary),
            ),
          if (allowUpper)
            analyticsField('Target condition', upper, [
              (false, 'Reach the target'),
              (true, 'Stay within the target'),
            ], (value) => setState(() => upper = value)),
          TextField(
            controller: target,
            keyboardType: duration
                ? TextInputType.text
                : TextInputType.numberWithOptions(
                    decimal: true,
                    signed: item?.tracker?.kind == TrackerKind.numeric,
                  ),
            decoration: InputDecoration(
              labelText: 'Target',
              suffixText: unit.isEmpty ? null : unit,
              hintText: duration ? 'Hours or h:mm' : null,
              errorText: target.text.isNotEmpty && !valid
                  ? 'Enter a valid target for this calculation.'
                  : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _date(true),
                icon: const Icon(Icons.calendar_today, size: 16),
                label: Text(
                  start == null
                      ? 'Set start date'
                      : 'Start · ${dates.formatMediumDate(start!)}',
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _date(false),
                icon: const Icon(Icons.calendar_today, size: 16),
                label: Text(
                  end == null
                      ? 'Set end date (optional)'
                      : 'End · ${dates.formatMediumDate(end!)}',
                ),
              ),
              if (end != null)
                IconButton(
                  tooltip: 'Clear end date',
                  onPressed: () => setState(() => end = null),
                  icon: const Icon(Icons.close, size: 18),
                ),
            ],
          ),
          if (badDates)
            Text(
              'End date must be on or after start date.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (maintenance)
            analyticsField('Calendar period', period, [
              (GoalPeriod.week, 'Week'),
              (GoalPeriod.month, 'Month'),
            ], (value) => setState(() => period = value)),
          if (template) ...[
            const Text('Display as'),
            Row(
              spacing: 8,
              children: [
                for (final choice in [false, true])
                  Expanded(child: _displayTile(choice)),
              ],
            ),
          ] else
            analyticsField('Display as', ring, [
              (false, 'Progress bar'),
              (true, 'Progress ring'),
            ], (value) => setState(() => ring = value)),
          if (!template)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Pin to Today'),
              value: todayPin,
              onChanged: (value) => setState(() => todayPin = value ?? false),
            ),
          if (todayPin && OdinLayout.windows)
            analyticsField('Today width', pinWidth, [
              if (pinWidth == PanelWidth.single) (PanelWidth.single, 'Single'),
              (PanelWidth.wide, PanelWidth.wide.label),
              (PanelWidth.full, PanelWidth.full.label),
            ], (value) => setState(() => pinWidth = value)),
        ],
      );
      final preview = sample == null
          ? Text(
              template
                  ? 'Enter a target to see the preview.'
                  : 'Choose a source, enter a target and set a start date.',
              style: TextStyle(color: context.odin.secondary),
            )
          : _preview(sample);
      final creating = id == null;
      return AnalyticsDialog(
        title: creating ? 'New goal' : 'Edit goal',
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
            onPressed: sample == null || submitting
                ? null
                : () {
                    final goal = creating
                        ? sample.update({'id': newRecordId()})
                        : sample;
                    submitEdit<GoalEdit>((
                      goal: goal,
                      today: todayPin,
                      placement: todayPin
                          ? (widget.todayPin ??
                                    ChartPin.forWidget(
                                      goalPlacementDefinition(goal),
                                      OdinLayout.windows,
                                    ))
                                .copyWith(width: pinWidth)
                          : null,
                    ), widget.persist);
                  },
            child: Text(creating ? 'Create' : 'Save changes'),
          ),
        ],
      );
    },
  );
}
