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

import '../trackers/trackers.dart';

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
    final first = DateTime(selected.year, selected.month);
    final days = DateTime(first.year, first.month + 1, 0).day;
    final l = MaterialLocalizations.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final items = plan.on(selected);
    final rest = trackerData.conditions(selected).rest;
    final period = trackerData.illness
        .where((item) => item.contains(selected))
        .firstOrNull;
    final weeklyEnabled = facts.history.enabled(ReviewKind.weekly, now);
    final weeklyHistory = facts.history.weekly.keys.toList()..sort();
    final selectedWeek = weekStart(selected);
    return PanelPair(
      Panel(
        'Month',
        Column(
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
            Wrap(
              children: [
                TextButton(
                  onPressed: () => select(today),
                  child: const Text('Go to today'),
                ),
                TextButton(
                  onPressed: () async {
                    final day = await pickDay(context, selected, 'Go to date');
                    if (context.mounted && day != null) select(day);
                  },
                  child: const Text('Go to date'),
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
                        _cell(
                          context,
                          first,
                          row * 7 + col + 2 - first.weekday,
                          days,
                          accent,
                        ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
      Column(
        children: [
          Panel(
            l.formatFullDate(selected),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_status(selected)),
                if (rest != null) Text(rest.label),
                if (period != null)
                  FreezeIndicator(
                    period,
                    active: period.end == null && selected == today,
                  ),
                TextButton.icon(
                  onPressed: () => _history(context),
                  icon: const Icon(Icons.history),
                  label: const Text('Task history'),
                ),
              ],
            ),
            titleAction: DayMenu(
              day: selected,
              today: today,
              rest: rest,
              repository: workspace.trackers,
              freeze: trackerData,
              freezeEnabled: freezeEnabled(facts.history.preferences),
            ),
          ),
          if (facts.history.enabled(ReviewKind.daily, now) ||
              facts.history.daily.containsKey(selected)) ...[
            const SizedBox(height: OdinLayout.gap),
            DailyReviewCard(selected, now, facts, workspace),
          ],
          const SizedBox(height: OdinLayout.gap),
          TaskPanel(selected, items, actions, key: ValueKey(selected)),
          const SizedBox(height: OdinLayout.gap),
          TrackerPanel(
            day: selected,
            today: today,
            data: trackerData,
            repository: workspace.trackers,
          ),
          const SizedBox(height: OdinLayout.gap),
          Panel(
            'Week',
            WeeklyReviewLinks(
              now,
              workspace,
              review: weeklyEnabled,
              historyWeek: facts.history.weekly.containsKey(selectedWeek)
                  ? selectedWeek
                  : weeklyEnabled
                  ? null
                  : weeklyHistory.lastOrNull,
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
  ) {
    if (n < 1 || n > days) return const SizedBox.shrink();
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
            child: Ink(
              decoration: BoxDecoration(
                color: highlighted ? accent.withValues(alpha: .2) : null,
                border: day == today ? Border.all(color: accent) : null,
                borderRadius: BorderRadius.circular(6),
              ),
              child: SizedBox(
                height: 44,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('$n'),
                    if (conditions.rest != null || conditions.frozen)
                      Icon(
                        conditions.frozen
                            ? Icons.ac_unit
                            : Icons.weekend_outlined,
                        size: 10,
                        color: secondary,
                      )
                    else if (completion != null)
                      Icon(
                        Icons.circle,
                        size: 5,
                        color: completion == 1 && !day.isAfter(today)
                            ? accent
                            : secondary,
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
