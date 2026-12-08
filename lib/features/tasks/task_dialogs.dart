import 'package:material_ui/material_ui.dart';

import 'task.dart';

Future<TaskDraft?> editTask(BuildContext context, [Task? task]) =>
    showDialog<TaskDraft>(
      context: context,
      builder: (context) => _TaskEditor(task),
    );

class _TaskEditor extends StatefulWidget {
  const _TaskEditor(this.task);
  final Task? task;

  @override
  State<_TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<_TaskEditor> {
  final form = GlobalKey<FormState>();
  late String title = widget.task?.title ?? '';
  late String reminder = widget.task?.reminderMinutes?.toString() ?? '';
  late int? start = widget.task?.startMinute;

  void save() {
    if (!form.currentState!.validate()) return;
    Navigator.pop(
      context,
      TaskDraft(
        title,
        startMinute: start,
        reminderMinutes: start == null ? null : int.tryParse(reminder.trim()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.task == null ? 'Add task' : 'Edit task'),
    content: Form(
      key: form,
      child: SingleChildScrollView(
        child: ListBody(
          children: [
            TextFormField(
              autofocus: true,
              initialValue: title,
              decoration: const InputDecoration(labelText: 'Task name'),
              onChanged: (value) => title = value,
              validator: (value) =>
                  value!.trim().isEmpty ? 'Enter a task name' : null,
              onFieldSubmitted: (_) => save(),
            ),
            const SizedBox(height: 8),
            Wrap(
              children: [
                TextButton.icon(
                  onPressed: () async {
                    final minute = start;
                    final value = await showTimePicker(
                      context: context,
                      initialTime: minute == null
                          ? TimeOfDay.now()
                          : timeOfDay(minute),
                    );
                    if (mounted && value != null) {
                      setState(() => start = value.hour * 60 + value.minute);
                    }
                  },
                  icon: const Icon(Icons.schedule),
                  label: Text(
                    start == null
                        ? 'Set start time'
                        : timeOfDay(start!).format(context),
                  ),
                ),
                if (start != null)
                  IconButton(
                    tooltip: 'Clear start time',
                    onPressed: () => setState(() {
                      start = null;
                      reminder = '';
                    }),
                    icon: const Icon(Icons.clear),
                  ),
              ],
            ),
            if (start != null)
              TextFormField(
                initialValue: reminder,
                decoration: const InputDecoration(
                  labelText: 'Remind minutes before',
                ),
                keyboardType: TextInputType.number,
                onChanged: (value) => reminder = value,
                validator: (value) {
                  final text = value!.trim();
                  final minutes = int.tryParse(text);
                  return text.isEmpty || (minutes != null && minutes >= 0)
                      ? null
                      : 'Enter a nonnegative number of minutes';
                },
                onFieldSubmitted: (_) => save(),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: save,
        child: Text(widget.task == null ? 'Add' : 'Save'),
      ),
    ],
  );
}

TimeOfDay timeOfDay(int minute) =>
    TimeOfDay(hour: minute ~/ 60, minute: minute % 60);

Future<List<TaskDraft>?> quickAddTasks(BuildContext context) {
  var drafts = <TaskDraft>[];
  return showDialog<List<TaskDraft>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: const Text('Quick add'),
        content: TextField(
          autofocus: true,
          minLines: 3,
          maxLines: 6,
          keyboardType: TextInputType.multiline,
          decoration: const InputDecoration(labelText: 'One task per line'),
          onChanged: (input) => update(() => drafts = TaskDraft.lines(input)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: drafts.isEmpty
                ? null
                : () => Navigator.pop(context, drafts),
            child: const Text('Add tasks'),
          ),
        ],
      ),
    ),
  );
}

Future<DateTime?> pickTaskDay(
  BuildContext context,
  DateTime initial,
  String title, {
  DateTime? exclude,
}) {
  final first = DateTime(1);
  final last = DateTime(9999, 12, 31);
  if (initial.isBefore(first)) initial = DateTime(1, 1, 2);
  if (initial.isAfter(last)) initial = DateTime(9999, 12, 30);
  return showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: first,
    lastDate: last,
    helpText: title,
    initialEntryMode: DatePickerEntryMode.inputOnly,
    selectableDayPredicate: (day) => day != exclude,
  );
}
