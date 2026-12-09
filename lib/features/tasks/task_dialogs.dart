import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';
import '../../app/obsidian.dart';
import '../../app/undo.dart';
import 'schedule_conflicts.dart';
import 'repeat_editor.dart';
import 'task_series.dart';
import '../../core/day.dart';
import 'task.dart';
import 'task_repository.dart';

Future<void> showTaskEditor(
  BuildContext context,
  TaskRepository repository,
  DateTime day, {
  Task? task,
  TaskSeries? series,
  DateTime? effective,
  DateSpan? range,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (context) =>
      _TaskEditor(repository, day, task, series, effective, range),
);

class _TaskEditor extends StatefulWidget {
  const _TaskEditor(
    this.repository,
    this.day,
    this.task,
    this.series,
    this.effective,
    this.range,
  );
  final TaskRepository repository;
  final DateTime day;
  final Task? task;
  final TaskSeries? series;
  final DateTime? effective;
  final DateSpan? range;

  @override
  State<_TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<_TaskEditor> {
  final form = GlobalKey<FormState>();
  TaskDraft? get original =>
      widget.task?.draft ?? widget.series?.occurrence(widget.day).draft;
  late DateTime day = widget.task?.day ?? widget.day;
  late String title = original?.title ?? '';
  late String reminder = original?.reminderMinutes?.toString() ?? '';
  late int? start = original?.startMinute;
  late int? end = original?.endMinute;
  late bool nextDay = original?.endsNextDay ?? false;
  late bool remind = original?.reminderMinutes != null;
  late RepeatRule? repeat = widget.series?.rule;
  bool saving = false, cancelled = false;
  int examined = 0;
  String? error;

  int get selectedDays => widget.range == null
      ? 1
      : daysBetween(widget.range!.start, widget.range!.end) + 1;
  bool get historicalBatch =>
      (repeat != null || widget.range != null) &&
      (widget.effective ?? repeat?.start ?? widget.range!.start).isBefore(
        widget.repository.today,
      );

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    final draft = TaskDraft(
      title,
      startMinute: start,
      endMinute: end,
      endsNextDay: nextDay,
      reminderMinutes: remind ? int.tryParse(reminder.trim()) : null,
    );
    if (widget.series != null && repeat == null) {
      setState(
        () => error =
            'Choose a repeat schedule, or stop the series from its menu.',
      );
      return;
    }
    if (!draft.validTime) {
      setState(
        () => error = 'End time must follow the start, within 24 hours.',
      );
      return;
    }
    setState(() {
      saving = true;
      cancelled = false;
      examined = 0;
      error = null;
    });
    if (historicalBatch) {
      final result = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Change task history?'),
          content: const Text(
            'This schedule includes past dates. Their task counts will be recalculated.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (!mounted || result != true) {
        if (mounted) setState(() => saving = false);
        return;
      }
    }
    final messenger = ScaffoldMessenger.of(context);
    final accepted = <ScheduleConflict>{};
    final batchAccepted = <DatedConflict>{};
    final skipped = <DateTime>{};
    try {
      while (mounted) {
        try {
          String? operation;
          if (repeat case final rule?) {
            operation = await widget.repository.saveSeries(
              rule,
              draft,
              seriesId: widget.series?.id,
              effective: widget.effective,
              accepted: batchAccepted,
              skipped: skipped,
              cancelled: () => cancelled || !mounted,
              progress: (n) {
                if (mounted) setState(() => examined = n);
              },
            );
          } else if (widget.range case final range?) {
            operation = await widget.repository.saveSpan(
              range,
              draft,
              accepted: batchAccepted,
              skipped: skipped,
              cancelled: () => cancelled || !mounted,
              progress: (n) {
                if (mounted) setState(() => examined = n);
              },
            );
          } else {
            await widget.repository.saveScheduled(
              day,
              draft,
              existing: widget.task,
              accepted: accepted,
            );
          }
          if (mounted) Navigator.pop(context);
          if (operation != null &&
              (widget.series != null ||
                  widget.range != null && repeat == null)) {
            await saveChange(
              messenger,
              () async => operation,
              undo: (
                message: widget.series == null
                    ? 'Tasks added'
                    : 'Schedule updated',
                restore: widget.repository.undo,
              ),
            );
          }
          return;
        } on ScheduleBatchWarning catch (warning) {
          if (!mounted) return;
          final decision = await _confirmBatchConflicts(
            context,
            warning,
            editing: widget.series != null,
          );
          if (decision == null) return;
          if (decision == _BatchDecision.skip) {
            skipped.addAll(warning.conflicts.map((item) => item.proposed));
          } else {
            batchAccepted.addAll(warning.conflicts);
          }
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
    } on ScheduleCheckCancelled {
      if (mounted) setState(() => error = 'Schedule check cancelled.');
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
      title: Text(
        widget.series != null
            ? 'Edit schedule'
            : widget.task == null
            ? 'Add task'
            : 'Edit task',
      ),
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
                title: Text(widget.range == null ? 'Date' : 'Date range'),
                subtitle: Text(
                  widget.range == null
                      ? MaterialLocalizations.of(context).formatCompactDate(day)
                      : '${MaterialLocalizations.of(context).formatCompactDate(widget.range!.start)}–'
                            '${MaterialLocalizations.of(context).formatCompactDate(widget.range!.end)}'
                            ' · $selectedDays days',
                ),
                trailing:
                    widget.range == null &&
                        widget.task == null &&
                        widget.series == null &&
                        repeat == null
                    ? const Icon(Icons.chevron_right)
                    : null,
                onTap:
                    widget.range != null ||
                        widget.task != null ||
                        widget.series != null ||
                        repeat != null ||
                        saving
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
              if (widget.task == null || widget.series != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Repeat'),
                  subtitle: Text(repeat?.label ?? 'Never'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: saving
                      ? null
                      : () async {
                          final choice = await pickRepeatRule(
                            context,
                            repeat?.start ?? widget.range?.start ?? day,
                            last: widget.range?.end,
                            initial: repeat,
                          );
                          if (mounted && choice != null) {
                            setState(() {
                              repeat = choice.rule;
                              if (repeat != null) day = repeat!.start;
                            });
                          }
                        },
                ),
              if (widget.range != null && repeat == null)
                const Text(
                  'One independent task on each selected date.',
                  style: TextStyle(color: secondary),
                ),
              if (repeat case final rule?) ...[
                Text(
                  'Series starts ${MaterialLocalizations.of(context).formatCompactDate(rule.start)}'
                  '${rule.last == null ? ' with no end date' : ' through ${MaterialLocalizations.of(context).formatCompactDate(rule.last!)}'}'
                  '${rule.total == null ? '' : ' ? ${rule.total} scheduled occurrences'}',
                  style: const TextStyle(color: secondary),
                ),
                if (!rule.bounded)
                  Text(
                    'Conflicts checked through ${MaterialLocalizations.of(context).formatCompactDate(localDay(rule.start.isAfter(widget.repository.today) ? rule.start : widget.repository.today, 29))}.',
                    style: const TextStyle(color: secondary),
                  ),
              ],
              if (saving && examined > 0) Text('Checked $examined dates'),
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
          onPressed: saving
              ? (repeat == null && widget.range == null
                    ? null
                    : () => setState(() => cancelled = true))
              : () => Navigator.pop(context),
          child: Text(saving ? 'Cancel check' : 'Cancel'),
        ),
        FilledButton(
          onPressed: saving ? null : save,
          child: Text(
            widget.series != null || widget.task != null
                ? 'Save'
                : widget.range != null && repeat == null
                ? 'Add $selectedDays ${selectedDays == 1 ? 'task' : 'tasks'}'
                : 'Add task',
          ),
        ),
      ],
    ),
  );
}

enum _BatchDecision { skip, allow }

Future<_BatchDecision?> _confirmBatchConflicts(
  BuildContext context,
  ScheduleBatchWarning warning, {
  bool editing = false,
}) {
  final dates = <DateTime, List<ScheduleConflict>>{};
  for (final item in warning.conflicts) {
    dates.putIfAbsent(item.proposed, () => []).add(item.existing);
  }
  final remaining = warning.proposed - dates.length;
  return showDialog<_BatchDecision>(
    context: context,
    builder: (context) {
      final localization = MaterialLocalizations.of(context);
      return AlertDialog(
        title: Text('${dates.length} schedule conflict dates'),
        scrollable: true,
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              if (!warning.bounded)
                Text(
                  'Checked through ${localization.formatCompactDate(warning.checkedThrough)}. Later dates may still conflict.',
                ),
              for (final entry in dates.entries.take(25)) ...[
                Text(
                  localization.formatMediumDate(entry.key),
                  style: const TextStyle(color: secondary),
                ),
                for (final match in entry.value.take(5))
                  Text(
                    '${match.title} · ${formatTaskTime(context, match.start, match.end, match.nextDay)}'
                    '${match.day == entry.key ? '' : ' (${localization.formatCompactDate(match.day)})'}'
                    '\n${match.minutes == null ? 'Time overlaps' : '${match.minutes} min overlap'}',
                  ),
                if (entry.value.length > 5)
                  Text('${entry.value.length - 5} more conflicts on this date'),
              ],
              if (dates.length > 25)
                Text('${dates.length - 25} more conflict dates'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Change schedule'),
          ),
          TextButton(
            onPressed: warning.bounded && remaining == 0
                ? null
                : () => Navigator.pop(context, _BatchDecision.skip),
            child: Text(
              warning.bounded
                  ? 'Skip conflicting dates · $remaining remain'
                  : 'Skip conflicting dates',
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _BatchDecision.allow),
            child: Text(
              editing
                  ? 'Save anyway'
                  : warning.bounded
                  ? 'Add all ${warning.proposed} anyway'
                  : 'Add anyway',
            ),
          ),
        ],
      );
    },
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
