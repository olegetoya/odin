import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';
import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../../core/persistence/database.dart';
import '../reviews/review_facts.dart';
import '../tasks/task_dialogs.dart';
import '../today/dashboard.dart';
import '../today/dashboard_grid.dart';
import '../today/dashboard_layout.dart';
import '../trackers/tracker.dart';
import 'analytics_config.dart';
import 'analytics_panels.dart';
import 'charts.dart';
import 'pin_editor.dart';
import 'statistics.dart';

enum _Tab {
  overview('Overview'),
  tasks('Tasks'),
  trackers('Trackers');

  const _Tab(this.label);
  final String label;
}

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
  late Future<List<AnalyticsTile>> loading = config.layout();
  List<AnalyticsTile>? saved, draft;
  StatsPeriod period = StatsPeriod.week;
  late DateTime anchor = localDay(widget.today);
  DateSpan? custom;
  _Tab tab = _Tab.overview;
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
  DateSpan get span => period.span(anchor, stats.first, stats.today, custom);

  @override
  Widget build(BuildContext context) {
    final range = span;
    final data = stats.totals(range);
    return Column(
      spacing: OdinLayout.gap,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final item in _Tab.values)
              ChoiceChip(
                label: Text(item.label),
                selected: tab == item,
                onSelected: (_) => setState(() {
                  tab = item;
                  draft = null;
                }),
              ),
          ],
        ),
        Column(
          spacing: 5,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final item in StatsPeriod.values)
                  ChoiceChip(
                    label: Text(item.label),
                    selected: period == item,
                    onSelected: (_) => _period(item),
                  ),
              ],
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                if (period != StatsPeriod.all && period != StatsPeriod.custom)
                  IconButton(
                    tooltip: 'Previous period',
                    icon: const Icon(Icons.chevron_left),
                    onPressed: period.shift(anchor, -1).year < 1
                        ? null
                        : () =>
                              setState(() => anchor = period.shift(anchor, -1)),
                  ),
                Text(spanLabel(context, range)),
                if (period != StatsPeriod.all &&
                    period != StatsPeriod.custom) ...[
                  IconButton(
                    tooltip: 'Next period',
                    icon: const Icon(Icons.chevron_right),
                    onPressed: period.shift(anchor, 1).isAfter(stats.today)
                        ? null
                        : () =>
                              setState(() => anchor = period.shift(anchor, 1)),
                  ),
                  TextButton(
                    onPressed: () => setState(() => anchor = stats.today),
                    child: const Text('Current period'),
                  ),
                ],
              ],
            ),
          ],
        ),
        switch (tab) {
          _Tab.overview => _overview(data),
          _Tab.tasks => _tasks(data),
          _Tab.trackers => _trackers(),
        },
      ],
    );
  }

  Future<void> _period(StatsPeriod next) async {
    if (next != StatsPeriod.custom) {
      setState(() {
        period = next;
        anchor = stats.today;
      });
      return;
    }
    final start = await pickDay(
      context,
      custom?.start ?? span.start,
      'Range start',
    );
    if (!mounted || start == null) return;
    final end = await pickDay(context, custom?.end ?? stats.today, 'Range end');
    if (!mounted || end == null) return;
    setState(() {
      period = next;
      custom = (start: earlier(start, end), end: later(start, end));
    });
  }

  Widget _overview(PeriodStatistics data) => FutureBuilder(
    future: loading,
    builder: (context, result) {
      final current = saved ?? result.data;
      if (current == null) {
        return result.hasError
            ? TextButton(
                onPressed: () => setState(() => loading = config.layout()),
                child: const Text('Could not load layout. Retry'),
              )
            : const Center(child: CircularProgressIndicator());
      }
      final tiles = draft ?? current;
      final hidden = AnalyticsPanel.values.where(
        (item) => !tiles.any((t) => t.panel == item),
      );
      return Column(
        spacing: OdinLayout.gap,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (draft == null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: () => setState(() => draft = [...current]),
                icon: const Icon(Icons.tune),
                label: const Text('Customize Insights'),
              ),
            )
          else
            Panel(
              'Customize Insights',
              Wrap(
                spacing: 8,
                children: [
                  if (hidden.isNotEmpty)
                    PopupMenuButton<AnalyticsPanel>(
                      tooltip: 'Add panel',
                      itemBuilder: (_) => [
                        for (final item in hidden)
                          PopupMenuItem(value: item, child: Text(item.label)),
                      ],
                      onSelected: (panel) => setState(
                        () => draft!.add((
                          panel: panel,
                          width: PanelWidth.single,
                        )),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('Add panel'),
                      ),
                    ),
                  TextButton(
                    onPressed: saving
                        ? null
                        : () => setState(
                            () => draft = AnalyticsConfig.defaults(),
                          ),
                    child: const Text('Reset to default'),
                  ),
                  TextButton(
                    onPressed: saving
                        ? null
                        : () => setState(() => draft = null),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: saving ? null : _saveLayout,
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
          if (tiles.isEmpty) const Text('No panels on this dashboard.'),
          DashboardGrid([
            for (final (index, tile) in tiles.indexed)
              (
                id: ValueKey(tile.panel),
                width: tile.width,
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
          ]),
        ],
      );
    },
  );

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
        IconButton(
          tooltip: 'Move ${tile.panel.label} earlier',
          icon: const Icon(Icons.arrow_upward, size: 18),
          onPressed: saving || index == 0
              ? null
              : () => setState(
                  () => draft!.insert(index - 1, draft!.removeAt(index)),
                ),
        ),
        IconButton(
          tooltip: 'Move ${tile.panel.label} later',
          icon: const Icon(Icons.arrow_downward, size: 18),
          onPressed: saving || index == draft!.length - 1
              ? null
              : () => setState(
                  () => draft!.insert(index + 1, draft!.removeAt(index)),
                ),
        ),
        PopupMenuButton<String>(
          tooltip: 'Customize ${tile.panel.label}',
          enabled: !saving,
          onSelected: (width) => setState(() {
            if (width == 'hide') {
              draft!.removeAt(index);
            } else {
              draft![index] = (
                panel: tile.panel,
                width: PanelWidth.values.byName(width),
              );
            }
          }),
          itemBuilder: (_) => [
            for (final width in PanelWidth.values)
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
    final layout = [...draft!];
    setState(() => saving = true);
    try {
      await config.saveLayout(layout);
      if (mounted) {
        setState(() {
          saved = layout;
          draft = null;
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
    AnalyticsPanel.metrics => _metrics(data),
    AnalyticsPanel.board => _board(data),
    AnalyticsPanel.trend => Panel(
      'Task trend',
      taskTrend(context, stats, span, ChartKind.bar),
      titleAction: _pinAction(),
    ),
    AnalyticsPanel.weekdays => _weekdayChart(data),
    AnalyticsPanel.goals => _goals(data),
    AnalyticsPanel.observations => _observations(data),
  };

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
    final end = earlier(span.end, stats.today);
    final weeks = (calendarDays((start: weekStart(span.start), end: end)) / 7)
        .ceil()
        .clamp(ActivityBoard.weeks, 53);
    final boardSpan = (
      start: localDay(weekStart(end), -7 * (weeks - 1)),
      end: end,
    );
    final maxCount = selected == _Heat.count
        ? stats.facts.tasks.days.entries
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
        ActivityBoard(
          widget.facts.tasks,
          widget.today,
          widget.openDay,
          end: end,
          visibleWeeks: weeks,
          legend:
              '· Future   — No plan   ◦ No data   R Rest   F Frozen\n'
              '$scale · Hold a cell for details',
          detailFor: (date) => _cell(selected, date, maxCount, boardSpan),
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
        : condition.rest != null
        ? 'R'
        : intensity != null
        ? ''
        : status == 'No plan'
        ? '—'
        : '◦';
    if (condition.frozen) status = 'Frozen · $status';
    if (condition.rest != null) status = 'Rest · $status';
    return (status: status, intensity: intensity, marker: marker);
  }

  Widget _weekdayChart(PeriodStatistics data) => Panel(
    'By day of week',
    DataChart(
      const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
      [
        (
          name: 'Planned',
          values: [
            for (final item in data.weekdays)
              item.planned == 0 ? null : item.planned.toDouble(),
          ],
        ),
        (
          name: 'Completed',
          values: [
            for (final item in data.weekdays)
              item.planned == 0 ? null : item.completed.toDouble(),
          ],
        ),
      ],
      kind: ChartKind.bar,
      unit: 'Tasks',
    ),
  );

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
              Text('Moved ${data.tasks.moved}'),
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
        PanelPair(_panel(AnalyticsPanel.trend, data), _weekdayChart(data)),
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
    onChanged: (id) => setState(() {
      trackerId = id;
      chartKind = null;
      compareId = null;
      rolling = null;
    }),
  );

  Widget _trackers() {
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
        _trackerPicker(),
        if (selected == null)
          TrackerDetails(stats, item, span, key: ValueKey((item.id, span)))
        else
          PanelPair(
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
                          onSelected: (_) => setState(() => chartKind = kind),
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
                            onSelected: (checked) =>
                                setState(() => rolling = checked ? days : null),
                          ),
                      ],
                    ),
                  if (rollingAvailable &&
                      compatible.isNotEmpty &&
                      selected != ChartKind.histogram)
                    DropdownButtonFormField<String>(
                      key: ValueKey(compareId),
                      initialValue: compareId ?? '',
                      decoration: const InputDecoration(
                        labelText: 'Combine with',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('One series'),
                        ),
                        for (final t in compatible)
                          DropdownMenuItem(value: t.id, child: Text(t.title)),
                      ],
                      onChanged: (value) => setState(() => compareId = value),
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
              titleAction: _pinAction(item, selected),
            ),
            TrackerDetails(stats, item, span, key: ValueKey((item.id, span))),
          ),
      ],
    );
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
