import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../tasks/task_panel.dart';
import '../trackers/tracker_row.dart';
import 'review_facts.dart';
import 'review_repository.dart';
import 'review_screen.dart';
import 'review_workspace.dart';

class DailyReviewCard extends StatelessWidget {
  const DailyReviewCard(
    this.day,
    this.today,
    this.facts,
    this.workspace, {
    super.key,
  });
  final DateTime day;
  final DateTime today;
  final ReviewFacts facts;
  final ReviewWorkspace workspace;

  @override
  Widget build(BuildContext context) {
    final summary = facts.on(day);
    final pastOrToday = !day.isAfter(localDay(today));
    return Panel(
      'Daily review',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${summary.status(today, facts.history.firstUse).label} · ${summary.reviewLabel}',
          ),
          if (pastOrToday)
            Wrap(
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.article_outlined),
                  label: Text(
                    summary.completed
                        ? 'Edit daily review'
                        : 'View daily review',
                  ),
                  onPressed: () =>
                      openDailyReview(context, workspace, day, today),
                ),
                if (!summary.completed)
                  TextButton(
                    onPressed: () => _quickCheckIn(context, workspace, day),
                    child: const Text('Quick check-in'),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

Future<void> openDailyReview(
  BuildContext context,
  ReviewWorkspace workspace,
  DateTime day,
  DateTime today,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await workspace.reviews.startDaily(day);
  } catch (_) {
    if (messenger.mounted) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not start the review.')),
      );
    }
    return;
  }
  if (!context.mounted) return;
  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => ReviewScreen(
        'Daily review',
        workspace,
        (_, facts) => _DailyForm(
          day: day,
          today: today,
          summary: facts.on(day),
          workspace: workspace,
        ),
      ),
    ),
  );
}

class _DailyForm extends StatefulWidget {
  const _DailyForm({
    required this.day,
    required this.today,
    required this.summary,
    required this.workspace,
  });
  final DateTime day;
  final DateTime today;
  final DayReviewSummary summary;
  final ReviewWorkspace workspace;

  @override
  State<_DailyForm> createState() => _DailyFormState();
}

class _DailyFormState extends State<_DailyForm> {
  final reflection = GlobalKey<ReviewTextFieldState>();
  Timer? recordedTimer;
  bool showMissing = false;
  bool recorded = false;
  bool finishing = false;

  @override
  void dispose() {
    recordedTimer?.cancel();
    super.dispose();
  }

  Future<void> _finish() async {
    setState(() {
      showMissing = true;
      finishing = true;
    });
    try {
      await reflection.currentState?.flush();
      if (!mounted || widget.summary.missing.isNotEmpty) return;
      final complete = await widget.workspace.finishDay(
        widget.day,
        widget.today,
      );
      if (mounted && complete) {
        setState(() => recorded = true);
        recordedTimer = Timer(const Duration(milliseconds: 1700), () {
          if (mounted) setState(() => recorded = false);
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not record this day.')),
        );
      }
    } finally {
      if (mounted) setState(() => finishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = widget.summary;
    final actions = TaskActions(widget.workspace.tasks);
    final pending = summary.tasks
        .where((task) => task.pending)
        .map((task) => task.id)
        .toSet();
    final count = summary.active.length;
    final missing = summary.missing;
    final l = MaterialLocalizations.of(context);
    return Column(
      spacing: OdinLayout.gap,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          l.formatFullDate(widget.day),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Text(
                '${summary.completeTasks} / ${summary.tasks.length} tasks complete',
              ),
              Text('${summary.trackerValues} / $count tracker values entered'),
              if (count > 0)
                LinearProgressIndicator(value: summary.trackerValues / count),
              if (summary.record?.mood case final ReviewMood mood)
                Text('Check-in · ${mood.label}'),
              if (summary.record?.note case final String note) Text(note),
            ],
          ),
          detail: summary.reviewLabel,
        ),
        Panel(
          'Tasks',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (summary.tasks.isEmpty) const Text('No tasks planned.'),
              for (final task in summary.tasks)
                if (task.movedTo case final DateTime target)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(task.title),
                    subtitle: Text('Moved to ${l.formatMediumDate(target)}'),
                  )
                else
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(task.title),
                    value: task.done,
                    onChanged: (value) => actions.run(
                      context,
                      'Task updated',
                      () => widget.workspace.tasks.complete(task, value!),
                    ),
                  ),
              if (pending.isNotEmpty)
                TextButton(
                  onPressed: () => actions.move(context, widget.day, pending),
                  child: const Text('Move unfinished tasks'),
                ),
            ],
          ),
        ),
        if (summary.active.isNotEmpty)
          Panel(
            'Trackers',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (summary.requiredHabits.isNotEmpty)
                  const Text(
                    'Record each required daily habit. Other entries are optional.',
                  ),
                for (final tracker in summary.active)
                  TrackerRow(
                    key: ValueKey(tracker.id),
                    tracker: tracker,
                    day: widget.day,
                    today: widget.today,
                    data: summary.trackers,
                    repository: widget.workspace.trackers,
                  ),
              ],
            ),
          ),
        Panel(
          'Reflection',
          ReviewTextField(
            'How did the day go? (optional)',
            summary.record?.reflection,
            (text) => widget.workspace.reviews.reflect(widget.day, text),
            key: reflection,
          ),
        ),
        if (showMissing && missing.isNotEmpty)
          Text(
            'Required entries missing: ${missing.map((tracker) => tracker.title).join(', ')}',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            child: recorded
                ? const Row(
                    key: ValueKey('recorded'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check),
                      SizedBox(width: 8),
                      Text('Day recorded'),
                    ],
                  )
                : FilledButton(
                    key: const ValueKey('complete'),
                    onPressed: summary.completed || finishing ? null : _finish,
                    child: Text(
                      summary.completed ? 'Recorded' : 'Complete day',
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

Future<void> _quickCheckIn(
  BuildContext context,
  ReviewWorkspace workspace,
  DateTime day,
) {
  final stream = workspace.watch();
  return showDialog<void>(
    context: context,
    builder: (context) => StreamBuilder<ReviewFacts>(
      stream: stream,
      builder: (context, snapshot) {
        final record = snapshot.data?.history.daily[day];
        return AlertDialog(
          title: const Text('Quick check-in'),
          content: SizedBox(
            width: 340,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (snapshot.hasError) const Text('Could not load check-in.'),
                  if (snapshot.hasData)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final mood in ReviewMood.values)
                          ChoiceChip(
                            label: Text(mood.label),
                            selected: record?.mood == mood,
                            onSelected: (_) async {
                              final messenger = ScaffoldMessenger.of(context);
                              try {
                                await workspace.reviews.checkIn(day, mood);
                              } catch (_) {
                                if (messenger.mounted) {
                                  messenger.showSnackBar(
                                    const SnackBar(
                                      content: Text('Could not save check-in.'),
                                    ),
                                  );
                                }
                              }
                            },
                          ),
                      ],
                    ),
                  if (record?.mood != null)
                    ReviewTextField(
                      'Note (optional)',
                      record?.note,
                      (text) => workspace.reviews.checkInNote(day, text),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    ),
  );
}
