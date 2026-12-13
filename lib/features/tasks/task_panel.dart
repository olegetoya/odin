import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/completion_checkbox.dart';
import '../../app/date_time.dart';

import '../../app/layout.dart';
import '../../app/panel_preview.dart';
import '../../app/sticky_disclosure.dart';

import '../../app/obsidian.dart';
import '../../app/undo.dart';
import 'task.dart';
import 'schedule_conflicts.dart';
import 'task_series_menu.dart';
import '../../core/day.dart';
import 'task_dialogs.dart';
import 'task_repository.dart';

class TaskActions {
  const TaskActions(this.repository);
  final TaskRepository repository;

  Future<void> run(
    BuildContext context,
    Future<String?> Function() change, {
    String? undoMessage,
  }) => runChange(
    context,
    change,
    undo: undoMessage == null
        ? null
        : (message: undoMessage, restore: repository.undo),
  );
}

class TaskPanel extends StatefulWidget {
  const TaskPanel(
    this.day,
    this.items,
    this.actions, {
    this.preview = false,
    this.title = 'Tasks',
    this.plan,
    this.agenda,
    this.openDay,
    super.key,
  });

  final bool preview;
  final String title;
  final TaskPlan? plan;
  final DateSpan? agenda;
  final ValueChanged<DateTime>? openDay;

  final DateTime day;
  final List<Task> items;
  final TaskActions actions;

  @override
  State<TaskPanel> createState() => _TaskPanelState();
}

class _TaskPanelState extends State<TaskPanel> {
  bool expanded = false;
  static const _daysPerPage = 7;
  int visibleDays = _daysPerPage;

  TaskRepository get repo => widget.actions.repository;
  DateTime get day => widget.day;

  Future<void> saveTask([Task? task]) => showTaskEditor(
    context,
    repo,
    day,
    task: task,
    range: task == null && widget.agenda?.start != widget.agenda?.end
        ? widget.agenda
        : null,
  );

  @override
  Widget build(BuildContext context) {
    if (widget.agenda case final span?) return _agenda(span);
    final items = displayTasks(widget.items);
    final complete = items.where((task) => task.done).length;
    final limit = OdinLayout.todayLimit;
    if (items.length <= limit) expanded = false;
    final rows = [for (final task in items) _row(task)];
    const empty = Text('No tasks planned.');
    return Panel(
      widget.title,
      widget.preview
          ? const SizedBox.shrink()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: rows.isEmpty ? [empty] : rows,
            ),
      buildPreview: !widget.preview
          ? null
          : (header) => PanelPreview(
              header: header,
              label: 'tasks',
              rows: rows,
              empty: empty,
              expanded: expanded,
              toggle: () => setState(() => expanded = !expanded),
            ),
      detail: '$complete / ${items.length}',
      inlineDetail: true,
      minimumHeaderHeight: 48,
      trailingTitleAction: true,
      titleAction: AddTaskButton(saveTask),
    );
  }

  Widget _agenda(DateSpan span) {
    final l = MaterialLocalizations.of(context);
    final format = l.formatCompactDate;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final weekday = DateFormat.E(locale);
    final fullWeekday = DateFormat.EEEE(locale);
    final long = span.end.isAfter(localDay(span.start, _daysPerPage - 1));
    final groups = widget.plan!.agenda(span).take(visibleDays + 1).toList();
    final more = long && groups.length > visibleDays;
    if (!more && groups.length < visibleDays) {
      visibleDays =
          ((groups.length + _daysPerPage - 1) ~/ _daysPerPage).clamp(
            1,
            visibleDays ~/ _daysPerPage,
          ) *
          _daysPerPage;
    }
    final shown = groups.take(visibleDays);
    final crossMonth =
        span.start.year != span.end.year || span.start.month != span.end.month;
    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (groups.isEmpty) const Text('No tasks planned.'),
        for (final (index, group) in shown.indexed) ...[
          if (index != 0) const Divider(height: 1),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: crossMonth ? 94 : 56,
                child: Tooltip(
                  message: l.formatFullDate(group.day),
                  excludeFromSemantics: true,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 4,
                      ),
                      minimumSize: const Size(44, 44),
                    ),
                    onPressed: () => widget.openDay?.call(group.day),
                    child: Semantics(
                      label:
                          '${fullWeekday.format(group.day)}, ${l.formatFullDate(group.day)}',
                      excludeSemantics: true,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            crossMonth
                                ? format(group.day)
                                : l.formatDecimal(group.day.day),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: crossMonth ? null : 20,
                              fontWeight: FontWeight.w700,
                              color: group.day == repo.today
                                  ? null
                                  : context.odin.text,
                            ),
                          ),
                          Text(
                            group.day == repo.today
                                ? 'Today'
                                : weekday.format(group.day),
                            style: TextStyle(color: context.odin.secondary),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final task in displayTasks(group.tasks)) _row(task),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    );
    final canCollapse = visibleDays > _daysPerPage;
    return Panel(
      widget.title,
      !more && !canCollapse
          ? rows
          : StickyDisclosure(
              body: rows,
              collapse: () => setState(() => visibleDays = _daysPerPage),
              footer: (collapse) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (more)
                    DisclosureButton(
                      'Show more',
                      false,
                      () => setState(() => visibleDays += _daysPerPage),
                    ),
                  if (canCollapse)
                    DisclosureButton('Show less', true, collapse),
                ],
              ),
            ),
      detail: formatDateSpan(l, span),
      inlineDetail: true,
      minimumHeaderHeight: 48,
      trailingTitleAction: true,
      titleAction: AddTaskButton(saveTask),
    );
  }

  Future<void> _actOnTask(Task task, {required bool deleting}) async {
    final plan = widget.plan;
    final id = task.seriesId;
    if (id == null || plan == null || task.day.isBefore(repo.today)) {
      if (deleting) {
        await widget.actions.run(
          context,
          () => repo.delete(task.day, {task.id}),
          undoMessage: 'Task deleted',
        );
      } else {
        await saveTask(task);
      }
      return;
    }
    final version = plan.series
        .where((item) => item.id == id && item.covers(task.day))
        .lastOrNull;
    if (version == null) {
      if (deleting) {
        await widget.actions.run(
          context,
          () => repo.delete(task.day, {task.id}),
          undoMessage: 'Task deleted',
        );
      } else {
        await saveTask(task);
      }
      return;
    }
    final scope = await _pickScope(task.day, deleting: deleting);
    if (!mounted || scope == null) return;
    if (scope.year == 0) {
      if (deleting) {
        await widget.actions.run(
          context,
          () => repo.delete(task.day, {task.id}),
          undoMessage: 'Task deleted',
        );
      } else {
        await saveTask(task);
      }
    } else if (deleting) {
      await stopTaskSeries(context, repo, version, scope);
    } else {
      await showTaskEditor(
        context,
        repo,
        scope,
        series: version,
        effective: scope,
      );
    }
  }

  Future<DateTime?> _pickScope(DateTime occurrence, {required bool deleting}) {
    final today = repo.today;
    final isToday = occurrence == today;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final date =
        (occurrence.year == today.year
                ? DateFormat.MMMd(locale)
                : DateFormat.yMMMd(locale))
            .format(occurrence);
    final options = [
      ('This task only', isToday ? 'Only today' : 'Only on $date', DateTime(0)),
      (
        'This and following tasks',
        isToday ? 'From today onwards' : 'From $date onwards',
        occurrence,
      ),
      if (!isToday) ('All upcoming tasks', 'From today onwards', today),
    ];
    return showDialog<DateTime>(
      context: context,
      builder: (context) => AlertDialog(
        shape: odinEditorShape,
        insetPadding: odinEditorInsets,
        scrollable: true,
        title: Text(deleting ? 'Delete repeating task' : 'Edit repeating task'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, (title, subtitle, effective))
                  in options.indexed) ...[
                if (i != 0) const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  minVerticalPadding: 12,
                  title: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    subtitle,
                    style: TextStyle(color: context.odin.secondary),
                  ),
                  onTap: () => Navigator.pop(context, effective),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  List<ScheduleConflict> _conflicts(Task task) {
    final plan = widget.plan;
    if (plan == null || task.startMinute == null || task.legacyTransferred) {
      return [];
    }
    return conflictsFor(task.day, task.draft, [
      for (final offset in [-1, 0, 1]) ...plan.on(localDay(task.day, offset)),
    ], excludeId: task.id);
  }

  Widget _row(Task task) {
    final start = task.startMinute;
    final reminder = task.reminderMinutes;
    final conflicts = _conflicts(task);
    return ListTile(
      key: ValueKey(task.id),
      contentPadding: EdgeInsets.zero,
      minLeadingWidth: 0,
      minTileHeight: widget.agenda != null ? 48 : null,
      horizontalTitleGap: 4,
      leading: CompletionCheckbox(
        semanticLabel: 'Complete ${task.title}',
        value: task.done,
        onChanged: (value) =>
            widget.actions.run(context, () => repo.complete(task, value!)),
      ),
      title: Text(
        task.title,
        maxLines: widget.preview ? 2 : null,
        overflow: widget.preview ? TextOverflow.ellipsis : null,
        style: TextStyle(
          decoration: task.done ? TextDecoration.lineThrough : null,
          color: task.done ? context.odin.secondary : null,
        ),
      ),
      subtitle: start == null && task.seriesId == null
          ? null
          : Wrap(
              spacing: 5,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (task.seriesId != null)
                  const Tooltip(
                    message: 'Repeating task',
                    child: Icon(Icons.repeat, size: 15),
                  ),
                if (start != null)
                  Text(
                    formatTaskTime(
                      context,
                      start,
                      task.endMinute,
                      task.endsNextDay,
                    ),
                  ),
                if (reminder != null) Text('$reminder min before'),
                if (conflicts.isNotEmpty)
                  InkWell(
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Schedule conflicts'),
                        scrollable: true,
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final other in conflicts)
                              Text(
                                '${other.title} · ${MaterialLocalizations.of(context).formatCompactDate(other.day)} · ${formatTaskTime(context, other.start, other.end, other.nextDay)}',
                              ),
                          ],
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 5),
                      child: Text('Schedule conflict'),
                    ),
                  ),
              ],
            ),
      onTap: () => _actOnTask(task, deleting: false),
      trailing: PopupMenuButton<String>(
        tooltip: 'Actions for ${task.title}',
        onSelected: (action) => _actOnTask(task, deleting: action == 'delete'),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'edit', child: Text('Edit')),
          PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
    );
  }
}
