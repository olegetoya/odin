import 'package:material_ui/material_ui.dart';

import '../../app/undo.dart';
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
