import 'package:material_ui/material_ui.dart';

import '../../app/undo.dart';
import '../../core/day.dart';
import 'task_dialogs.dart';
import 'task_repository.dart';
import 'task_series.dart';

Future<void> stopTaskSeries(
  BuildContext context,
  TaskRepository repository,
  TaskSeries series,
  DateTime first,
) async {
  final date = MaterialLocalizations.of(context).formatCompactDate(first);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Stop repeating task?'),
      content: Text(
        'Stop scheduling "${series.title}" from $date. Completed tasks and earlier dates are kept.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Stop'),
        ),
      ],
    ),
  );
  if (!context.mounted || confirmed != true) return;
  await runChange(
    context,
    () => repository.saveSeries(
      null,
      null,
      seriesId: series.id,
      effective: first,
    ),
    undo: (message: 'Repeating task stopped', restore: repository.undo),
  );
}

Future<void> showRepeatingTasks(
  BuildContext context,
  TaskRepository repository,
) => showDialog<void>(
  context: context,
  builder: (_) => _RepeatingTasks(repository),
);

class _RepeatingTasks extends StatefulWidget {
  const _RepeatingTasks(this.repository);
  final TaskRepository repository;

  @override
  State<_RepeatingTasks> createState() => _RepeatingTasksState();
}

class _RepeatingTasksState extends State<_RepeatingTasks> {
  late final plan = widget.repository.watch();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Repeating tasks'),
    scrollable: true,
    content: SizedBox(
      width: 420,
      child: StreamBuilder(
        stream: plan,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Text('Could not load schedules.');
          final facts = snapshot.data;
          if (facts == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final today = widget.repository.today;
          final groups = <String, List<TaskSeries>>{};
          for (final version in facts.series) {
            groups.putIfAbsent(version.id, () => []).add(version);
          }
          if (groups.isEmpty) return const Text('No repeating tasks.');
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final group in groups.values)
                Builder(
                  builder: (context) {
                    DateTime? next;
                    TaskSeries chosen = group.last;
                    for (final version in group) {
                      var date = version.next(today);
                      while (date != null &&
                          !facts
                              .on(date)
                              .any((task) => task.seriesId == version.id)) {
                        date = version.next(localDay(date, 1));
                      }
                      if (date != null &&
                          (next == null || date.isBefore(next))) {
                        next = date;
                        chosen = version;
                      }
                    }
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(chosen.title),
                      subtitle: Text(
                        '${chosen.rule.label}\n${next == null ? 'Ended' : 'Next: ${MaterialLocalizations.of(context).formatCompactDate(next)}'}',
                      ),
                      trailing: next == null
                          ? null
                          : PopupMenuButton<String>(
                              tooltip: 'Manage ${chosen.title}',
                              onSelected: (action) async {
                                if (action == 'stop') {
                                  await stopTaskSeries(
                                    context,
                                    widget.repository,
                                    chosen,
                                    today,
                                  );
                                } else {
                                  await showTaskEditor(
                                    context,
                                    widget.repository,
                                    today,
                                    series: chosen,
                                    effective: today,
                                  );
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Edit schedule'),
                                ),
                                PopupMenuItem(
                                  value: 'stop',
                                  child: Text('Stop'),
                                ),
                              ],
                            ),
                    );
                  },
                ),
            ],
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
  );
}
