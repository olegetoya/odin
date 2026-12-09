import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../tasks/task_panel.dart';
import '../today/dashboard.dart';
import 'review_facts.dart';
import 'review_repository.dart';
import 'review_screen.dart';
import 'review_workspace.dart';

DateTime latestWeeklyReview(DateTime now) =>
    localDay(weekStart(now), now.weekday == DateTime.sunday ? 0 : -7);

class WeeklyReviewLinks extends StatelessWidget {
  const WeeklyReviewLinks(
    this.now,
    this.workspace, {
    this.planning = true,
    this.review = false,
    this.historyWeek,
    super.key,
  });
  final DateTime now;
  final ReviewWorkspace workspace;
  final bool planning;
  final bool review;
  final DateTime? historyWeek;

  @override
  Widget build(BuildContext context) => Wrap(
    children: [
      if (review || historyWeek != null)
        TextButton.icon(
          icon: const Icon(Icons.article_outlined),
          label: Text(review ? 'Weekly review' : 'Weekly review history'),
          onPressed: () => openWeekly(
            context,
            workspace,
            now,
            planning: false,
            firstWeek: historyWeek,
          ),
        ),
      if (planning)
        TextButton.icon(
          icon: const Icon(Icons.calendar_view_week),
          label: const Text('Weekly planning'),
          onPressed: () => openWeekly(context, workspace, now, planning: true),
        ),
    ],
  );
}

Future<void> openWeekly(
  BuildContext context,
  ReviewWorkspace workspace,
  DateTime now, {
  required bool planning,
  DateTime? firstWeek,
}) => Navigator.push<void>(
  context,
  MaterialPageRoute(
    builder: (_) => _WeekRoute(workspace, now, planning, firstWeek),
  ),
);

class _WeekRoute extends StatefulWidget {
  const _WeekRoute(this.workspace, this.now, this.planning, this.firstWeek);
  final ReviewWorkspace workspace;
  final DateTime now;
  final bool planning;
  final DateTime? firstWeek;

  @override
  State<_WeekRoute> createState() => _WeekRouteState();
}

class _WeekRouteState extends State<_WeekRoute> {
  late DateTime week =
      widget.firstWeek ??
      (widget.planning ? localDay(weekStart(widget.now), 7) : _latestReview);
  late DateTime selected = week;
  DateTime get _latestReview => latestWeeklyReview(widget.now);

  void _switch(int offset) => setState(() {
    week = localDay(week, offset);
    selected = week;
  });

  @override
  Widget build(BuildContext context) => ReviewScreen(
    widget.planning ? 'Weekly planning' : 'Weekly review',
    widget.workspace,
    (context, facts) {
      final l = MaterialLocalizations.of(context);
      final average = widget.planning ? facts.weeklyAverage(widget.now) : null;
      final historyOnly =
          !widget.planning &&
          !facts.history.enabled(ReviewKind.weekly, widget.now);
      final recorded = facts.history.weekly.keys.toList()..sort();
      final previous = recorded.where((date) => date.isBefore(week)).lastOrNull;
      final next = recorded.where((date) => date.isAfter(week)).firstOrNull;
      return Column(
        spacing: OdinLayout.gap,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Panel(
            'Week',
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous week',
                  onPressed: historyOnly
                      ? (previous == null
                            ? null
                            : () => setState(() => week = previous))
                      : () => _switch(-7),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    '${l.formatMediumDate(week)} – ${l.formatMediumDate(localDay(week, 6))}',
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: 'Next week',
                  onPressed: historyOnly
                      ? (next == null
                            ? null
                            : () => setState(() => week = next))
                      : !widget.planning && !week.isBefore(_latestReview)
                      ? null
                      : () => _switch(7),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
          if (widget.planning) ...[
            Panel(
              'Daily plans',
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (var i = 0; i < 7; i++)
                    _dayChip(context, facts, localDay(week, i)),
                ],
              ),
            ),
            TaskPanel(
              selected,
              facts.tasks.on(selected),
              TaskActions(widget.workspace.tasks),
              plan: facts.tasks,
              key: ValueKey(selected),
            ),
            Panel(
              'Planning assistant',
              Text(
                average == null
                    ? 'No closed weeks with history yet.'
                    : '${average.planned.toStringAsFixed(1)} planned and ${average.completed.toStringAsFixed(1)} completed tasks per week across ${average.weeks} closed weeks.',
              ),
            ),
          ] else if (!historyOnly || facts.history.weekly.containsKey(week))
            _WeeklyForm(
              week,
              widget.now,
              widget.workspace,
              facts,
              key: ValueKey(week),
            ),
        ],
      );
    },
  );

  Widget _dayChip(BuildContext context, ReviewFacts facts, DateTime day) {
    final date = MaterialLocalizations.of(context).formatMediumDate(day);
    return ChoiceChip(
      label: Text('$date · ${facts.tasks.on(day).length}'),
      selected: selected == day,
      onSelected: (_) => setState(() => selected = day),
    );
  }
}

class _WeeklyForm extends StatefulWidget {
  const _WeeklyForm(
    this.week,
    this.now,
    this.workspace,
    this.facts, {
    super.key,
  });
  final DateTime week;
  final DateTime now;
  final ReviewWorkspace workspace;
  final ReviewFacts facts;

  @override
  State<_WeeklyForm> createState() => _WeeklyFormState();
}

class _WeeklyFormState extends State<_WeeklyForm> {
  final wentWell = GlobalKey<ReviewTextFieldState>();
  final improve = GlobalKey<ReviewTextFieldState>();
  bool saving = false;

  @override
  Widget build(BuildContext context) {
    final facts = widget.facts;
    final summary = facts.week(widget.week, widget.now);
    final previous = facts.week(localDay(widget.week, -7), widget.now);
    final record = facts.history.weekly[widget.week];
    return Column(
      spacing: OdinLayout.gap,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel('Summary', _metrics(summary)),
        if (previous.hasData) Panel('Previous week', _metrics(previous)),
        Panel(
          'Reflection',
          Column(
            spacing: 8,
            children: [
              ReviewTextField(
                'What went well?',
                record?.wentWell,
                (value) => widget.workspace.reviews.weeklyText(
                  widget.week,
                  wentWell: true,
                  value: value,
                ),
                key: wentWell,
              ),
              ReviewTextField(
                'What could be improved?',
                record?.improve,
                (value) => widget.workspace.reviews.weeklyText(
                  widget.week,
                  wentWell: false,
                  value: value,
                ),
                key: improve,
              ),
            ],
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: record?.completedAt != null || saving ? null : _save,
              child: Text(
                record?.completedAt != null
                    ? 'Week recorded'
                    : 'Complete weekly review',
              ),
            ),
            TextButton(
              onPressed: () => openWeekly(
                context,
                widget.workspace,
                widget.now,
                planning: true,
                firstWeek: localDay(widget.week, 7),
              ),
              child: const Text('Plan next week'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _metrics(WeeklySummary data) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 4,
    children: [
      Text(
        '${data.completedTasks} / ${data.planned} tasks complete · ${percent(data.completion)}',
      ),
      Text('${data.perfectDays} ideal days'),
      if (data.reports > 0 || data.expectedReports > 0)
        Text(
          '${data.reports} daily reports · ${data.expectedReports} scheduled days',
        ),
      if (data.habits.isEmpty) const Text('No weekly habits.'),
      for (final item in data.habits)
        Text(
          '${item.tracker.title} · ${item.progress.weekCount} / ${item.progress.weekTarget}'
          '${item.progress.weekFrozen ? ' · Frozen' : ''}',
        ),
    ],
  );

  Future<void> _save() async {
    setState(() => saving = true);
    try {
      await wentWell.currentState?.flush();
      await improve.currentState?.flush();
      await widget.workspace.reviews.completeWeekly(widget.week);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not record this week.')),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}
