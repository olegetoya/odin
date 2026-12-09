import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';

import '../../app/layout.dart';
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
import '../trackers/day_conditions.dart';
import '../trackers/day_menu.dart';
import '../trackers/tracker.dart';

import '../today/today_trackers.dart';
import '../insights/statistics.dart';
import 'calendar_day_status.dart';
import 'calendar_period.dart';
import 'range_picker.dart';

class CalendarPage extends StatefulWidget {
  const CalendarPage(
    this.selected,
    this.now,
    this.facts,
    this.select,
    this.actions,
    this.workspace, {
    super.key,
  });
  final DateTime selected;
  final DateTime now;
  final ReviewFacts facts;
  final ValueChanged<DateTime> select;
  final TaskActions actions;
  final ReviewWorkspace workspace;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  DateSpan? range;
  DateTime? monthCursor, anchor, panStart;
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

  @override
  void didUpdateWidget(CalendarPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected) {
      range = null;
      monthCursor = null;
      anchor = null;
      awaitEnd = false;
    }
  }

  void _clear() {
    setState(() {
      range = null;
      monthCursor = null;
      anchor = null;
      awaitEnd = false;
    });
  }

  void _singleDay(DateTime day) {
    if (range != null) _clear();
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

  DateTime? _dayAt(Offset position) {
    for (final MapEntry(key: key, value: value) in cells.entries) {
      final box = value.currentContext?.findRenderObject();
      if (box is RenderBox &&
          box.hasSize &&
          (Offset.zero & box.size).contains(box.globalToLocal(position))) {
        return key;
      }
    }
    return null;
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

  Widget _rangeLabel(BuildContext context, DateSpan span) {
    final accent = Theme.of(context).colorScheme.primary;
    final dates = DateFormat.MMMd(
      Localizations.localeOf(context).toLanguageTag(),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: accent),
        color: accent.withValues(alpha: .13),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.only(left: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${dates.format(span.start)}–${dates.format(span.end)}'
                ' · ${calendarDays(span)} days selected',
                style: TextStyle(color: accent, fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              onPressed: _clear,
              tooltip: 'Clear date range',
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stats = Statistics.cached(facts, now);
    return PopScope(
      canPop: range == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && range != null) _clear();
      },
      child: CallbackShortcuts(
        bindings: {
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
              final overviewWidth = split ? 230.0 : width;
              final monthWidth = split
                  ? width - overviewWidth - OdinLayout.gap
                  : width;
              final panelWidth = split ? (width - OdinLayout.gap) / 2 : width;
              final month = _month(context, monthWidth);
              final activeRange = range;
              final overview = activeRange == null
                  ? _overview(context, stats, compact: !split)
                  : CalendarPeriodOverview(stats, activeRange);
              final tasks = TaskPanel(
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
              );
              final trackers = activeRange != null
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
                      panelWidth: panelWidth,
                      key: ValueKey(('Calendar trackers', selected)),
                    );
              return Column(
                spacing: OdinLayout.gap,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (activeRange != null)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: split ? 430 : width,
                        ),
                        child: _rangeLabel(context, activeRange),
                      ),
                    ),
                  if (split) ...[
                    EqualHeightPanels(
                      first: month,
                      second: overview,
                      secondWidth: overviewWidth,
                    ),
                    EqualHeightPanels(
                      first: tasks,
                      second: trackers,
                      secondWidth: panelWidth,
                    ),
                  ] else ...[
                    month,
                    overview,
                    tasks,
                    trackers,
                  ],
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
            spacing: 6,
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
              GestureDetector(
                supportedDevices: const {PointerDeviceKind.mouse},
                dragStartBehavior: DragStartBehavior.down,
                onPanStart: (details) =>
                    panStart = _dayAt(details.globalPosition),
                onPanUpdate: (details) {
                  final end = _dayAt(details.globalPosition);
                  if (panStart != null && end != null) {
                    _chooseRange(panStart!, end);
                  }
                },
                onPanEnd: (_) => panStart = null,
                onPanCancel: () => panStart = null,
                child: GestureDetector(
                  supportedDevices: const {
                    PointerDeviceKind.touch,
                    PointerDeviceKind.stylus,
                  },
                  onLongPressStart: (details) {
                    final start = _dayAt(details.globalPosition);
                    if (start == null) return;
                    if (facts.history.preferences['habit_haptics'] != 0) {
                      HapticFeedback.selectionClick();
                    }
                    panStart = start;
                    _chooseRange(start, start, pending: true);
                  },
                  onLongPressMoveUpdate: (details) {
                    final end = _dayAt(details.globalPosition);
                    if (panStart != null &&
                        end != null &&
                        (end != panStart || !awaitEnd)) {
                      _chooseRange(panStart!, end);
                    }
                  },
                  onLongPressEnd: (_) => panStart = null,
                  onLongPressCancel: () => panStart = null,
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
      titleAction: PopupMenuButton<String>(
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
      key: const ValueKey('Calendar month'),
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
    final period = trackerData.illness
        .where((item) => item.contains(selected))
        .firstOrNull;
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
    final taskRate = future ? null : fraction(tasks.completed, tasks.planned);
    final habitRate = future ? null : fraction(completeHabits, habits.length);
    Widget metric(
      String title,
      String value,
      double? progress, {
      String? detail,
    }) => Column(
      spacing: 5,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: const TextStyle(color: secondary)),
        Text(
          value,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: progress == null
                ? secondary
                : Theme.of(context).colorScheme.primary,
          ),
        ),
        if (progress == null)
          const SizedBox(height: 4, child: ColoredBox(color: progressTrack))
        else
          LinearProgressIndicator(
            value: progress,
            minHeight: 4,
            semanticsLabel: title,
          ),
        if (detail != null)
          Text(detail, style: const TextStyle(color: secondary, fontSize: 12)),
      ],
    );

    final taskMetric = metric(
      'Task completion',
      percent(taskRate),
      taskRate,
      detail: future
          ? '${summary.tasks.length} tasks planned'
          : '${tasks.completed} / ${tasks.planned} tasks completed',
    );
    final habitMetric = metric(
      'Daily habits',
      habitRate == null ? 'N/A' : '$completeHabits / ${habits.length}',
      habitRate,
    );
    return Panel(
      'Day overview',
      Column(
        spacing: 6,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.formatCompactDate(selected),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(
            DateFormat.EEEE('en_US').format(selected),
            style: const TextStyle(color: secondary),
          ),
          Text(status.label),
          if (status.reviewPending)
            const Text(
              'Review pending',
              style: TextStyle(color: secondary, fontSize: 12),
            ),
          if (period != null)
            FreezeIndicator(
              period,
              active: period.end == null && selected == today,
            ),
          const Divider(color: border, height: 12),
          if (compact)
            Row(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: taskMetric),
                Expanded(child: habitMetric),
              ],
            )
          else ...[
            taskMetric,
            const Divider(color: border, height: 12),
            habitMetric,
          ],
          TextButton.icon(
            onPressed: () => _history(context),
            icon: const Icon(Icons.history),
            label: const Text('Task history'),
          ),
        ],
      ),
      key: const ValueKey('Calendar day summary'),
      headerGap: 4,
      titleAction: DayMenu(
        day: selected,
        today: today,
        repository: workspace.trackers,
        freeze: trackerData,
        freezeEnabled: freezeEnabled(facts.history.preferences),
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
    final conditions = trackerData.conditions(day);
    final span = range;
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
      if (conditions.frozen) 'Habits frozen',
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
                      color: highlighted || day == today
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
                        child: conditions.frozen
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

  void _history(BuildContext context) {
    final history = actions.repository.history(selected);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Task history'),
        content: SizedBox(
          width: 360,
          height: 300,
          child: FutureBuilder<List<TaskEvent>>(
            future: history,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Text('Could not load task history.');
              }
              final events = snapshot.data;
              if (events == null) {
                return const Center(
                  heightFactor: 1,
                  child: CircularProgressIndicator(),
                );
              }
              if (events.isEmpty) {
                return const Text('No task changes recorded.');
              }
              final l = MaterialLocalizations.of(context);
              return ListView.builder(
                itemCount: events.length,
                itemBuilder: (context, index) {
                  final event = events[index];
                  final local = event.at.toLocal();
                  final label = switch (event.kind) {
                    'add' => 'Added',
                    'edit' => 'Edited',
                    'completion' => event.after.done ? 'Completed' : 'Reopened',
                    'delete' => 'Deleted',
                    'copy' => 'Copied',
                    'move' => 'Legacy planning change',
                    'reorder' => 'Reordered',
                    _ => 'Change undone',
                  };
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(event.after.title),
                    subtitle: Text(
                      '$label · ${l.formatMediumDate(local)} ${TimeOfDay.fromDateTime(local).format(context)}',
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
