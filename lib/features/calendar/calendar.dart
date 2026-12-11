import 'dart:convert';
import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';

import '../../app/layout.dart';
import '../../app/page_controls.dart';
import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../reviews/daily_review.dart';
import '../reviews/review_facts.dart';
import '../reviews/review_repository.dart';
import '../reviews/review_workspace.dart';
import '../reviews/weekly_review.dart';
import '../tasks/task.dart';
import '../tasks/task_panel.dart';
import '../tasks/task_series_menu.dart';
import '../today/dashboard.dart';
import '../trackers/day_menu.dart';
import '../trackers/day_conditions.dart';
import '../today/dashboard_grid.dart';
import '../today/dashboard_layout.dart';
import '../trackers/tracker.dart';

import '../today/today_trackers.dart';
import '../insights/statistics.dart';
import 'calendar_day_status.dart';
import 'calendar_overview.dart';
import 'calendar_period.dart';
import 'range_picker.dart';

enum _CalendarPanel {
  month('Month'),
  overview('Day / Period overview'),
  tasks('Tasks'),
  trackers('Trackers');

  const _CalendarPanel(this.label);
  final String label;
}

typedef _CalendarTile = ({_CalendarPanel panel, PanelWidth width});

class CalendarPage extends StatefulWidget {
  const CalendarPage(
    this.selected,
    this.now,
    this.facts,
    this.select,
    this.actions,
    this.workspace, {
    this.frame,
    super.key,
  });
  final DateTime selected;
  final DateTime now;
  final ReviewFacts facts;
  final ValueChanged<DateTime> select;
  final TaskActions actions;
  final ReviewWorkspace workspace;

  final PageFrame? frame;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  DateSpan? range;
  ({DateTime first, DateTime last, bool pending})? dragSelection;
  DateTime? monthCursor, anchor;
  bool awaitEnd = false;
  final cells = <DateTime, GlobalKey>{};

  DateTime get selected => widget.selected;
  DateTime get now => widget.now;
  DateTime get today => localDay(now);
  ReviewFacts get facts => widget.facts;
  TaskPlan get plan => facts.tasks;
  TaskActions get actions => widget.actions;
  TrackerSnapshot get trackerData => facts.trackers;
  ReviewWorkspace get workspace => widget.workspace;

  static List<_CalendarTile> _defaults() => [
    for (final panel in _CalendarPanel.values)
      (panel: panel, width: PanelWidth.single),
  ];

  String get _layoutKey =>
      'calendar.layout.${OdinLayout.windows ? 'windows' : 'android'}';
  late final Future<List<_CalendarTile>?> _loading = _readLayout();
  List<_CalendarTile>? _saved, _draft;
  bool _standardDraft = false;
  bool _saving = false;

  Future<List<_CalendarTile>?> _readLayout() async {
    final row = await workspace.tasks.db
        .customSelect(
          'SELECT value FROM analytics_preferences WHERE name = ?',
          variables: [Variable(_layoutKey)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    try {
      final entries = jsonDecode(row.read<String>('value'));
      if (entries is! List) return null;
      final seen = <_CalendarPanel>{};
      final tiles = [
        for (final entry in entries.whereType<Map>())
          if (_CalendarPanel.values
                  .where((panel) => panel.name == entry['panel'])
                  .firstOrNull
              case final _CalendarPanel panel when seen.add(panel))
            (
              panel: panel,
              width:
                  PanelWidth.values
                      .where((width) => width.name == entry['width'])
                      .firstOrNull ??
                  PanelWidth.single,
            ),
      ];
      if (!seen.contains(_CalendarPanel.month)) {
        tiles.insert(0, (panel: _CalendarPanel.month, width: PanelWidth.full));
      }
      return tiles;
    } on FormatException {
      return null;
    }
  }

  Future<void> _saveLayout() async {
    final tiles = [..._draft!];
    final standard = _standardDraft;
    setState(() => _saving = true);
    try {
      await workspace.tasks.db.customStatement(
        'INSERT OR REPLACE INTO analytics_preferences(name, value) VALUES (?, ?)',
        [
          _layoutKey,
          jsonEncode(
            standard
                ? null
                : [
                    for (final tile in tiles)
                      {'panel': tile.panel.name, 'width': tile.width.name},
                  ],
          ),
        ],
      );
      if (mounted)
        setState(() {
          _saved = standard ? _defaults() : tiles;
          _draft = null;
        });
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save calendar layout.')),
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  bool _usingDefault(List<_CalendarTile> tiles) =>
      tiles.length == _CalendarPanel.values.length &&
      tiles.indexed.every(
        (entry) =>
            entry.$2.panel.index == entry.$1 &&
            entry.$2.width == PanelWidth.single,
      );

  void _cancelLayout() => setState(() => _draft = null);

  void _move(int from, int to) => setState(() {
    _standardDraft = false;
    _draft!.insert(to, _draft!.removeAt(from));
  });

  Widget _editor(List<_CalendarTile> tiles) {
    final hidden = _CalendarPanel.values.where(
      (panel) => !tiles.any((tile) => tile.panel == panel),
    );
    return CustomizeActions(
      'Customize Calendar',
      cancel: _saving ? null : _cancelLayout,
      done: _saving ? null : _saveLayout,
      options: [
        if (hidden.isNotEmpty)
          PopupMenuButton<_CalendarPanel>(
            enabled: !_saving,
            onSelected: (panel) => setState(() {
              _standardDraft = false;
              tiles.add((panel: panel, width: PanelWidth.single));
            }),
            itemBuilder: (_) => [
              for (final panel in hidden)
                PopupMenuItem(value: panel, child: Text(panel.label)),
            ],
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Text('Add panel'),
            ),
          ),
        TextButton(
          onPressed: _saving
              ? null
              : () => setState(() {
                  _standardDraft = true;
                  _draft = _defaults();
                }),
          child: const Text('Reset to default'),
        ),
      ],
    );
  }

  Widget _editablePanel(_CalendarTile tile, Widget child) {
    final index = _draft!.indexOf(tile);
    final label = tile.panel.label;
    return DragTarget<_CalendarPanel>(
      onWillAcceptWithDetails: (event) => !_saving && event.data != tile.panel,
      onAcceptWithDetails: (event) =>
          _move(_draft!.indexWhere((item) => item.panel == event.data), index),
      builder: (context, candidates, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: candidates.isEmpty
                ? raised
                : Theme.of(context).colorScheme.primary.withValues(alpha: .18),
            borderRadius: BorderRadius.circular(8),
            child: Row(
              children: [
                if (!_saving && _draft!.length > 1)
                  Draggable<_CalendarPanel>(
                    data: tile.panel,
                    feedback: Material(
                      color: raised,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(label),
                      ),
                    ),
                    child: Tooltip(
                      message: 'Drag $label to reorder',
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 12,
                        ),
                        child: Icon(
                          Icons.drag_indicator,
                          color: secondary,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: 'Move $label earlier',
                  onPressed: _saving || index == 0
                      ? null
                      : () => _move(index, index - 1),
                  icon: const Icon(Icons.arrow_upward, size: 18),
                ),
                IconButton(
                  tooltip: 'Move $label later',
                  onPressed: _saving || index + 1 == _draft!.length
                      ? null
                      : () => _move(index, index + 1),
                  icon: const Icon(Icons.arrow_downward, size: 18),
                ),
                PopupMenuButton<String>(
                  enabled: !_saving,
                  tooltip: 'Customize $label',
                  onSelected: (action) => setState(() {
                    _standardDraft = false;
                    if (action == 'hide') {
                      _draft!.removeAt(index);
                    } else {
                      _draft![index] = (
                        panel: tile.panel,
                        width: PanelWidth.values.byName(action),
                      );
                    }
                  }),
                  itemBuilder: (_) => [
                    if (OdinLayout.windows)
                      for (final width in PanelWidth.values)
                        CheckedPopupMenuItem(
                          checked: tile.width == width,
                          value: width.name,
                          child: Text(width.label),
                        ),
                    if (tile.panel != _CalendarPanel.month)
                      const PopupMenuItem(
                        value: 'hide',
                        child: Text('Hide panel'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          ExcludeFocus(child: IgnorePointer(child: child)),
        ],
      ),
    );
  }

  @override
  void didUpdateWidget(CalendarPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected) {
      range = null;
      dragSelection = null;
      monthCursor = null;
      anchor = null;
      awaitEnd = false;
    }
  }

  void _clear() {
    setState(() {
      range = null;
      dragSelection = null;
      anchor = null;
      awaitEnd = false;
    });
  }

  void _singleDay(DateTime day) {
    if (range != null) _clear();
    if (monthCursor != null) setState(() => monthCursor = null);
    widget.select(day);
  }

  void _monthChange(DateTime day) {
    if (range == null) {
      widget.select(day);
    } else {
      setState(() => monthCursor = day);
    }
  }

  void _chooseDay(DateTime day) {
    if (HardwareKeyboard.instance.isShiftPressed || awaitEnd) {
      _chooseRange(anchor ?? selected, day);
    } else {
      _singleDay(day);
    }
  }

  void _chooseRange(DateTime start, DateTime end, {bool pending = false}) {
    setState(() {
      monthCursor ??= selected;
      range = orderedDays(start, end);
      anchor = start;
      awaitEnd = pending;
    });
  }

  Future<void> _selectRange() async {
    final result = await pickPlannerRange(
      context,
      range ?? (start: selected, end: selected),
    );
    if (!mounted || result == null) return;
    _chooseRange(result.start, result.end);
    setState(() => monthCursor = result.start);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _loading,
    builder: (context, snapshot) {
      final saved = _saved ?? snapshot.data ?? _defaults();
      final draft = _draft;
      return PageControls(
        frame: widget.frame,
        customizeLabel: 'Customize Calendar',
        customize:
            draft == null && snapshot.connectionState == ConnectionState.done
            ? () => setState(() {
                _standardDraft = _usingDefault(saved);
                _draft = [...saved];
              })
            : null,
        cancel: draft == null || _saving ? null : _cancelLayout,
        body: _calendar(draft ?? saved),
      );
    },
  );

  Widget _calendar(List<_CalendarTile> tiles) {
    final stats = Statistics.cached(facts, now);
    final activeRange = range;
    final editing = _draft != null;
    Widget panel(_CalendarPanel id, double width, {bool compact = true}) =>
        switch (id) {
          _CalendarPanel.month => _month(context, width),
          _CalendarPanel.overview =>
            activeRange == null
                ? _overview(context, stats, compact: compact)
                : CalendarPeriodOverview(
                    stats,
                    activeRange,
                    onClear: _clear,
                    compact: compact,
                  ),
          _CalendarPanel.tasks => TaskPanel(
            selected,
            activeRange == null
                ? plan.on(selected)
                : plan
                      .between(activeRange.start, activeRange.end)
                      .values
                      .expand((tasks) => tasks)
                      .toList(),
            actions,
            preview: true,
            range: activeRange,
            openDay: _singleDay,
            plan: facts.tasks,
            key: ValueKey(('Calendar tasks', selected, activeRange)),
          ),
          _CalendarPanel.trackers =>
            activeRange != null
                ? CalendarPeriodTrackers(
                    stats,
                    activeRange,
                    _singleDay,
                    key: ValueKey(activeRange),
                  )
                : TodayTrackers(
                    selected,
                    trackerData,
                    workspace.trackers,
                    calendarToday: today,
                    panelWidth: width,
                    key: ValueKey(('Calendar trackers', selected)),
                  ),
        };
    return PopScope(
      canPop: editing || range == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !editing && range != null) _clear();
      },
      child: CallbackShortcuts(
        bindings: {
          if (!editing)
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (range != null) _clear();
            },
        },
        child: Focus(
          autofocus: true,
          child: LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth;
              final split =
                  OdinLayout.windows && width >= OdinLayout.pairBreakpoint;
              if (_usingDefault(tiles) && !editing && split) {
                final monthWidth = width - 230 - OdinLayout.gap;
                final half = (width - OdinLayout.gap) / 2;
                return Column(
                  spacing: OdinLayout.gap,
                  children: [
                    EqualHeightPanels(
                      first: panel(_CalendarPanel.month, monthWidth),
                      second: panel(
                        _CalendarPanel.overview,
                        230,
                        compact: false,
                      ),
                      secondWidth: 230,
                      firstDefinesHeight: true,
                    ),
                    EqualHeightPanels(
                      first: panel(_CalendarPanel.tasks, half),
                      second: panel(_CalendarPanel.trackers, half),
                      secondWidth: half,
                    ),
                  ],
                );
              }
              return Column(
                spacing: OdinLayout.gap,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (editing) _editor(tiles),
                  DashboardGrid(
                    [
                      for (final tile in tiles)
                        (
                          id: ValueKey(tile.panel),
                          width: split ? tile.width : PanelWidth.full,
                          child: LayoutBuilder(
                            builder: (context, box) {
                              final child = panel(tile.panel, box.maxWidth);
                              return editing
                                  ? _editablePanel(tile, child)
                                  : child;
                            },
                          ),
                        ),
                    ],
                    buildPair: editing
                        ? null
                        : (first, second, firstWidth, secondWidth) {
                            final a = (first as ValueKey<_CalendarPanel>).value;
                            final b =
                                (second as ValueKey<_CalendarPanel>).value;
                            final panels = {a, b};
                            final previews = panels.containsAll([
                              _CalendarPanel.tasks,
                              _CalendarPanel.trackers,
                            ]);
                            final calendar = panels.containsAll([
                              _CalendarPanel.month,
                              _CalendarPanel.overview,
                            ]);
                            if (!previews && !calendar) return null;
                            return EqualHeightPanels(
                              first: panel(a, firstWidth),
                              second: panel(b, secondWidth),
                              secondWidth: secondWidth,
                              firstDefinesHeight:
                                  calendar && a == _CalendarPanel.month,
                            );
                          },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _month(BuildContext context, double panelWidth) {
    final display = monthCursor ?? selected;
    final first = DateTime(display.year, display.month);
    final days = DateTime(first.year, first.month + 1, 0).day;
    final l = MaterialLocalizations.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final gridWidth = math.min(
      392.0,
      panelWidth - 2 * (Panel.inset + Panel.outline),
    );
    final side = gridWidth / 7 - 4;
    cells.removeWhere(
      (day, _) => day.year != first.year || day.month != first.month,
    );
    return Panel(
      'Month',
      Center(
        child: SizedBox(
          width: gridWidth,
          child: Column(
            spacing: OdinLayout.windows ? 6 : 2,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Previous month',
                    onPressed: first == DateTime(1)
                        ? null
                        : () => _monthChange(
                            DateTime(first.year, first.month - 1),
                          ),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      l.formatMonthYear(first),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next month',
                    onPressed: first == DateTime(9999, 12)
                        ? null
                        : () => _monthChange(
                            DateTime(first.year, first.month + 1),
                          ),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              RangeGestureRegion(
                cells: cells,
                haptics: facts.history.preferences['habit_haptics'] != 0,
                select: (start, end, pending) => setState(() {
                  dragSelection = (first: start, last: end, pending: pending);
                }),
                finish: (cancelled) {
                  final drag = dragSelection;
                  if (drag == null) return;
                  setState(() => dragSelection = null);
                  if (!cancelled) {
                    _chooseRange(drag.first, drag.last, pending: drag.pending);
                  }
                },
                child: Table(
                  children: [
                    TableRow(
                      children: [
                        for (final s in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                          Center(
                            child: Text(
                              s,
                              style: const TextStyle(color: secondary),
                            ),
                          ),
                      ],
                    ),
                    for (
                      var row = 0;
                      row < ((days + first.weekday - 1) / 7).ceil();
                      row++
                    )
                      TableRow(
                        children: [
                          for (var col = 0; col < 7; col++)
                            Padding(
                              padding: const EdgeInsets.all(2),
                              child: _cell(
                                context,
                                first,
                                row * 7 + col + 2 - first.weekday,
                                days,
                                accent,
                                side,
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => _singleDay(today),
                    child: const Text('Go to today'),
                  ),
                  TextButton(
                    onPressed: () async {
                      final day = await pickDay(
                        context,
                        selected,
                        'Go to date',
                      );
                      if (context.mounted && day != null) _singleDay(day);
                    },
                    child: const Text('Go to date'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      headerGap: OdinLayout.windows ? 14 : 6,
      titleAction: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (freezeEnabled(facts.history.preferences))
            StreakFreezeButton(
              trackerData,
              workspace.trackers,
              day: today,
              compact: !OdinLayout.windows || panelWidth < 430,
            ),
          PopupMenuButton<String>(
            tooltip: 'Month actions',
            onSelected: (action) {
              if (action == 'range') {
                _selectRange();
              } else {
                showRepeatingTasks(context, actions.repository);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'range', child: Text('Select range')),
              PopupMenuItem(value: 'repeat', child: Text('Repeating tasks')),
            ],
          ),
        ],
      ),
      key: const ValueKey('Calendar month'),
      trailingTitleAction: true,
    );
  }

  Widget _overview(
    BuildContext context,
    Statistics stats, {
    required bool compact,
  }) {
    final l = MaterialLocalizations.of(context);
    final summary = stats.day(selected);
    final future = selected.isAfter(today);
    final status = calendarDayStatus(summary, today, facts.history.firstUse);
    final week = weekStart(selected);
    final daily = facts.history.enabled(ReviewKind.daily, selected);
    final lastReview = latestWeeklyReview(now);
    final reviewWeek = week.isAfter(lastReview) ? lastReview : week;
    final weekly =
        !future &&
        facts.history.enabled(ReviewKind.weekly, now) &&
        facts.history.enabled(ReviewKind.weekly, reviewWeek);
    final weeklyHistory = facts.history.weekly.keys.toList()..sort();
    final weeklyDate = facts.history.weekly.containsKey(week)
        ? week
        : weekly
        ? reviewWeek
        : weeklyHistory.lastOrNull;
    final tasks = stats.taskCounts((start: selected, end: selected));
    final habits = summary.requiredHabits;
    final completeHabits = habits
        .where((tracker) => trackerData.value(tracker, selected) == true)
        .length;
    return CalendarOverview(
      title: 'Day overview',
      dates: l.formatCompactDate(selected),
      caption: DateFormat.EEEE('en_US').format(selected),
      status: status.label,
      compact: compact,
      tasks: tasks,
      habits: (done: completeHabits, total: habits.length),
      futurePlannedTasks: future ? summary.tasks.length : null,
      key: const ValueKey('Calendar day summary'),
      titleAction: DayMenu(
        day: selected,
        today: today,
        repository: workspace.trackers,
        extraActions: [
          if (!future && (daily || summary.record != null))
            (
              label: summary.completed
                  ? 'Edit daily review'
                  : 'View daily review',
              run: () => openDailyReview(context, workspace, selected, now),
            ),
          if (!future && daily && !summary.completed)
            (
              label: 'Quick check-in',
              run: () => openQuickCheckIn(context, workspace, selected),
            ),
          (
            label: 'Weekly planning',
            run: () => openWeekly(
              context,
              workspace,
              now,
              planning: true,
              firstWeek: week,
            ),
          ),
          if (weeklyDate != null)
            (
              label: weekly ? 'Weekly review' : 'Weekly review history',
              run: () => openWeekly(
                context,
                workspace,
                now,
                planning: false,
                firstWeek: weeklyDate,
              ),
            ),
        ],
      ),
    );
  }

  Widget _cell(
    BuildContext context,
    DateTime first,
    int n,
    int days,
    Color accent,
    double side,
  ) {
    if (n < 1 || n > days) return SizedBox.square(dimension: side);
    final day = DateTime(first.year, first.month, n);
    final completion = plan.completionOn(day);
    final frozen = !day.isAfter(today) && trackerData.conditions(day).frozen;
    final drag = dragSelection;
    final span = drag == null ? range : orderedDays(drag.first, drag.last);
    final inRange =
        span != null && !day.isBefore(span.start) && !day.isAfter(span.end);
    final endpoint = span != null && (day == span.start || day == span.end);
    final highlighted = span == null ? day == selected : inRange;
    final ink = Theme.of(context).colorScheme.onPrimary;
    final summary = facts.on(day);
    final status = calendarDayStatus(summary, today, facts.history.firstUse);
    final label = [
      MaterialLocalizations.of(context).formatFullDate(day),
      status.label,
      if (endpoint) day == span.start ? 'Range start' : 'Range end',
      if (day.isAfter(today) && summary.tasks.isNotEmpty)
        '${summary.tasks.length} tasks planned'
      else if (completion != null)
        '${percent(completion)} of tasks complete',
      if (status.reviewPending) 'Review pending',
      if (frozen) 'Habits frozen',
    ].join(' · ');
    return Tooltip(
      message: label,
      triggerMode: TooltipTriggerMode.manual,
      excludeFromSemantics: true,
      child: Semantics(
        selected: highlighted,
        label: label,
        button: true,
        onTap: () => _chooseDay(day),
        child: ExcludeSemantics(
          child: InkWell(
            onTap: () => _chooseDay(day),
            child: KeyedSubtree(
              key: cells.putIfAbsent(day, GlobalKey.new),
              child: SizedBox.square(
                key: ValueKey(('Calendar date', day)),
                dimension: side,
                child: Ink(
                  decoration: BoxDecoration(
                    color: endpoint
                        ? accent
                        : highlighted
                        ? accent.withValues(alpha: .2)
                        : null,
                    border: Border.all(
                      color: (span == null && highlighted) || day == today
                          ? accent
                          : Colors.transparent,
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '$n',
                            style: TextStyle(
                              color: endpoint
                                  ? ink
                                  : inRange
                                  ? accent
                                  : null,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 11,
                        child: frozen
                            ? Icon(
                                Icons.ac_unit,
                                size: 10,
                                color: endpoint ? ink : secondary,
                              )
                            : completion != null
                            ? Icon(
                                Icons.circle,
                                size: 5,
                                color: endpoint
                                    ? ink
                                    : completion == 1 && !day.isAfter(today)
                                    ? accent
                                    : secondary,
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
