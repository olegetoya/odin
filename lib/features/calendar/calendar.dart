import 'dart:math' as math;

import 'package:intl/intl.dart';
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
import '../today/dashboard.dart';
import '../trackers/day_conditions.dart';
import '../trackers/day_menu.dart';
import '../trackers/tracker.dart';

import '../today/today_trackers.dart';
import '../insights/statistics.dart';

class CalendarPage extends StatelessWidget {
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
  DateTime get today => localDay(now);
  final ReviewFacts facts;
  TaskPlan get plan => facts.tasks;
  final ValueChanged<DateTime> select;
  final TaskActions actions;
  TrackerSnapshot get trackerData => facts.trackers;
  final ReviewWorkspace workspace;

  @override
  Widget build(BuildContext context) {
    final stats = Statistics.cached(facts, now);
    return LayoutBuilder(
      builder: (context, box) {
        final width = math.min(box.maxWidth, 1200.0);
        final split = OdinLayout.windows && width >= OdinLayout.pairBreakpoint;
        final overviewWidth = split ? 230.0 : width;
        final monthWidth = split
            ? width - overviewWidth - OdinLayout.gap
            : width;
        final panelWidth = split ? (width - OdinLayout.gap) / 2 : width;
        final month = _month(context, monthWidth);
        final overview = _overview(context, stats, compact: !split);
        final tasks = TaskPanel(
          selected,
          plan.on(selected),
          actions,
          preview: true,
          key: ValueKey(('Calendar tasks', selected)),
        );
        final trackers = TodayTrackers(
          selected,
          trackerData,
          workspace.trackers,
          calendarToday: today,
          panelWidth: panelWidth,
          key: ValueKey(('Calendar trackers', selected)),
        );
        return Center(
          child: SizedBox(
            width: width,
            child: Column(
              spacing: OdinLayout.gap,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
            ),
          ),
        );
      },
    );
  }

  Widget _month(BuildContext context, double panelWidth) {
    final first = DateTime(selected.year, selected.month);
    final days = DateTime(first.year, first.month + 1, 0).day;
    final l = MaterialLocalizations.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final gridWidth = math.min(
      392.0,
      panelWidth - 2 * (Panel.inset + Panel.outline),
    );
    final side = gridWidth / 7 - 4;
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
                        : () => select(DateTime(first.year, first.month - 1)),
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
                        : () => select(DateTime(first.year, first.month + 1)),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              Table(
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
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => select(today),
                    child: const Text('Go to today'),
                  ),
                  TextButton(
                    onPressed: () async {
                      final day = await pickDay(
                        context,
                        selected,
                        'Go to date',
                      );
                      if (context.mounted && day != null) select(day);
                    },
                    child: const Text('Go to date'),
                  ),
                ],
              ),
            ],
          ),
        ),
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
    final status = summary.status(today, facts.history.firstUse);
    final rest = trackerData.conditions(selected).rest;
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
    final statusLabel = switch (status) {
      DayStatus.rest when future => 'Future · Rest day',
      DayStatus.frozen when future => 'Future · Frozen',
      DayStatus.rest => 'Rest day',
      DayStatus.frozen => 'Frozen',
      _ when future => 'Future',
      DayStatus.perfect => 'Perfect day',
      DayStatus.unplanned => 'No plan',
      DayStatus.unconfirmed when selected == today && !summary.completed =>
        'In progress',
      _ => status.label,
    };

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
          Text(statusLabel),
          if (rest != null)
            Text(rest.label, style: const TextStyle(color: secondary)),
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
        rest: rest,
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

  String _status(DateTime day) {
    final value = plan.completionOn(day);
    if (value == null) {
      return day.isAfter(today) ? 'Future · No plan' : 'No plan';
    }
    return day.isAfter(today)
        ? 'Future · Plan scheduled'
        : '${percent(value)} of tasks complete';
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
    final highlighted = day == selected;
    final label = [
      MaterialLocalizations.of(context).formatFullDate(day),
      _status(day),
      facts.on(day).status(today, facts.history.firstUse).label,
      if (conditions.rest != null) conditions.rest!.label,
      if (conditions.frozen) 'Habits frozen',
    ].join(' · ');
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        selected: highlighted,
        label: label,
        button: true,
        onTap: () => select(day),
        child: ExcludeSemantics(
          child: InkWell(
            onTap: () => select(day),
            child: SizedBox.square(
              key: ValueKey(('Calendar date', day)),
              dimension: side,
              child: Ink(
                decoration: BoxDecoration(
                  color: highlighted ? accent.withValues(alpha: .2) : null,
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
                        child: Text('$n'),
                      ),
                    ),
                    SizedBox(
                      height: 11,
                      child: conditions.rest != null || conditions.frozen
                          ? Icon(
                              conditions.frozen
                                  ? Icons.ac_unit
                                  : Icons.weekend_outlined,
                              size: 10,
                              color: secondary,
                            )
                          : completion != null
                          ? Icon(
                              Icons.circle,
                              size: 5,
                              color: completion == 1 && !day.isAfter(today)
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
                    'move' =>
                      event.before == null
                          ? 'Moved here'
                          : 'Moved to ${l.formatMediumDate(event.after.movedTo!)}',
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
