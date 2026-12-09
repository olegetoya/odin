import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';
import '../../app/obsidian.dart';
import 'schedule_conflicts.dart';
import 'task.dart';
import 'task_repository.dart';

Future<void> showTaskEditor(
  BuildContext context,
  TaskRepository repository,
  DateTime day, {
  Task? task,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (context) => _TaskEditor(repository, day, task),
);

class _TaskEditor extends StatefulWidget {
  const _TaskEditor(this.repository, this.day, this.task);
  final TaskRepository repository;
  final DateTime day;
  final Task? task;

  @override
  State<_TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<_TaskEditor> {
  final form = GlobalKey<FormState>();
  late DateTime day = widget.task?.day ?? widget.day;
  late String title = widget.task?.title ?? '';
  late String reminder = widget.task?.reminderMinutes?.toString() ?? '';
  late int? start = widget.task?.startMinute;
  late int? end = widget.task?.endMinute;
  late bool nextDay = widget.task?.endsNextDay ?? false;
  late bool remind = widget.task?.reminderMinutes != null;
  bool saving = false;
  String? error;

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    final draft = TaskDraft(
      title,
      startMinute: start,
      endMinute: end,
      endsNextDay: nextDay,
      reminderMinutes: remind ? int.tryParse(reminder.trim()) : null,
    );
    if (!draft.validTime) {
      setState(
        () => error = 'End time must follow the start, within 24 hours.',
      );
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final accepted = <ScheduleConflict>{};
    try {
      while (mounted) {
        try {
          await widget.repository.saveScheduled(
            day,
            draft,
            existing: widget.task,
            accepted: accepted,
          );
          if (mounted) Navigator.pop(context);
          return;
        } on ScheduleConflictWarning catch (warning) {
          if (!mounted) return;
          final allow = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              scrollable: true,
              title: const Text('Schedule conflict'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final item in warning.conflicts)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(item.title),
                      subtitle: Text(
                        '${MaterialLocalizations.of(context).formatMediumDate(item.day)}\n'
                        '${formatTaskTime(context, item.start, item.end, item.nextDay)}'
                        ' \u00b7 ${item.minutes == null ? 'Time overlaps' : '${item.minutes} min overlap'}',
                      ),
                    ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Change time'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(
                    widget.task == null ? 'Add anyway' : 'Save anyway',
                  ),
                ),
              ],
            ),
          );
          if (allow != true) return;
          accepted.addAll(warning.conflicts);
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not save this task. Try again.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _setTime(bool isEnd) async {
    final value = isEnd ? end ?? start : start;
    final selected = await showTimePicker(
      context: context,
      initialTime: value == null ? TimeOfDay.now() : timeOfDay(value),
    );
    if (!mounted || selected == null) return;
    setState(() {
      final minute = selected.hour * 60 + selected.minute;
      if (isEnd) {
        end = minute;
      } else {
        start = minute;
      }
      error = null;
    });
  }

  Future<void> _clearStart() async {
    if (end != null || remind) {
      final clear = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Clear start time?'),
          content: const Text('The end time and reminder will be cleared.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Clear time'),
            ),
          ],
        ),
      );
      if (!mounted || clear != true) return;
    }
    setState(() {
      start = null;
      end = null;
      nextDay = false;
      remind = false;
      reminder = '';
      error = null;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      scrollable: true,
      title: Text(widget.task == null ? 'Add task' : 'Edit task'),
      content: SizedBox(
        width: 380,
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              TextFormField(
                autofocus: true,
                enabled: !saving,
                initialValue: title,
                decoration: const InputDecoration(labelText: 'Task name'),
                onChanged: (value) => title = value,
                validator: (value) =>
                    value!.trim().isEmpty ? 'Enter a task name' : null,
                onFieldSubmitted: (_) => save(),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Date'),
                subtitle: Text(
                  MaterialLocalizations.of(context).formatCompactDate(day),
                ),
                trailing: widget.task == null
                    ? const Icon(Icons.chevron_right)
                    : null,
                onTap: widget.task != null || saving
                    ? null
                    : () async {
                        final date = await pickDay(context, day, 'Task date');
                        if (mounted && date != null) setState(() => day = date);
                      },
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: saving ? null : () => _setTime(false),
                    icon: const Icon(Icons.schedule),
                    label: Text(
                      start == null
                          ? 'Set start time'
                          : timeOfDay(start!).format(context),
                    ),
                  ),
                  if (start != null) ...[
                    TextButton(
                      onPressed: saving ? null : () => _setTime(true),
                      child: Text(
                        end == null
                            ? 'Set end time'
                            : timeOfDay(end!).format(context),
                      ),
                    ),
                    if (end != null)
                      IconButton(
                        tooltip: 'Clear end time',
                        onPressed: saving
                            ? null
                            : () => setState(() {
                                end = null;
                                nextDay = false;
                                error = null;
                              }),
                        icon: const Icon(Icons.close),
                      ),
                    IconButton(
                      tooltip: 'Clear start time',
                      onPressed: saving ? null : _clearStart,
                      icon: const Icon(Icons.clear_all),
                    ),
                  ],
                ],
              ),
              if (end != null)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ends next day'),
                  value: nextDay,
                  onChanged: saving
                      ? null
                      : (value) => setState(() {
                          nextDay = value!;
                          error = null;
                        }),
                ),
              if (start != null)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Reminder'),
                  value: remind,
                  onChanged: saving
                      ? null
                      : (value) => setState(() => remind = value!),
                ),
              if (start != null && remind)
                TextFormField(
                  initialValue: reminder,
                  enabled: !saving,
                  decoration: const InputDecoration(
                    labelText: 'Remind minutes before',
                  ),
                  keyboardType: TextInputType.number,
                  onChanged: (value) => reminder = value,
                  validator: (value) => (int.tryParse(value!.trim()) ?? -1) < 0
                      ? 'Enter a nonnegative number of minutes'
                      : null,
                ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: saving ? null : save,
          child: Text(widget.task == null ? 'Add task' : 'Save'),
        ),
      ],
    ),
  );
}

TimeOfDay timeOfDay(int minute) =>
    TimeOfDay(hour: minute ~/ 60, minute: minute % 60);

String formatTaskTime(BuildContext context, int start, int? end, bool nextDay) {
  final begin = timeOfDay(start).format(context);
  return end == null
      ? begin
      : '$begin\u2013${timeOfDay(end).format(context)}${nextDay ? ' +1' : ''}';
}

class AddTaskButton extends StatelessWidget {
  const AddTaskButton(this.onPressed, {super.key});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return IconButton(
      tooltip: 'Add task',
      onPressed: onPressed,
      style: IconButton.styleFrom(
        foregroundColor: accent,
        backgroundColor: Color.alphaBlend(
          accent.withValues(alpha: .10),
          surface,
        ),
        side: BorderSide(color: accent),
        shape: const CircleBorder(),
        minimumSize: const Size.square(44),
      ),
      icon: const Icon(Icons.add),
    );
  }
}
