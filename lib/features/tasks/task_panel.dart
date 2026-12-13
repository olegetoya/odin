import 'package:material_ui/material_ui.dart';

import '../../app/completion_checkbox.dart';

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
    this.range,
    this.openDay,
    this.manageRepeatingTasks = false,
    super.key,
  });

  final bool preview;
  final bool manageRepeatingTasks;
  final String title;
  final TaskPlan? plan;
  final DateSpan? range;
  final ValueChanged<DateTime>? openDay;

  final DateTime day;
  final List<Task> items;
  final TaskActions actions;

  @override
  State<TaskPanel> createState() => _TaskPanelState();
}

class _TaskPanelState extends State<TaskPanel> {
  bool expanded = false;
  int pageSize = 50;

  TaskRepository get repo => widget.actions.repository;
  DateTime get day => widget.day;

  Future<void> saveTask([Task? task]) => showTaskEditor(
    context,
    repo,
    day,
    task: task,
    range: task == null ? widget.range : null,
  );

  @override
  Widget build(BuildContext context) {
    final grouped = <DateTime, List<Task>>{};
    final range = widget.range;
    if (range != null) {
      for (final task in widget.items) {
        (grouped[task.day] ??= []).add(task);
      }
    }
    final dates = grouped.keys.toList()..sort();
    final items = range == null
        ? displayTasks(widget.items)
        : [for (final date in dates) ...displayTasks(grouped[date]!)];
    final complete = items.where((task) => task.done).length;
    final limit = OdinLayout.todayLimit;
    if (items.length <= limit) expanded = false;
    final rows = [
      for (final (index, task) in items.indexed)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (range != null &&
                (index == 0 || items[index - 1].day != task.day))
              TextButton(
                onPressed: () => widget.openDay?.call(task.day),
                child: Text(
                  MaterialLocalizations.of(context).formatFullDate(task.day),
                ),
              ),
            _row(task),
          ],
        ),
    ];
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
              expandedRows: range == null ? null : pageSize,
              toggle: () => setState(() {
                expanded = !expanded;
                pageSize = 50;
              }),
              morePage: DisclosureButton(
                'Show more tasks',
                false,
                () => setState(() => pageSize += 50),
              ),
            ),
      detail: range != null && range.start.isAfter(repo.today)
          ? '${items.length} planned'
          : '$complete / ${items.length}',
      inlineDetail: true,
      minimumHeaderHeight: 48,
      trailingTitleAction: true,
      titleAction:
          widget.manageRepeatingTasks &&
              (widget.plan?.series.isNotEmpty ?? false)
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Repeating tasks',
                  onPressed: () => showRepeatingTasks(context, repo),
                  icon: const Icon(Icons.repeat),
                ),
                AddTaskButton(saveTask),
              ],
            )
          : AddTaskButton(saveTask),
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
    final scope = await showDialog<DateTime>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(deleting ? 'Delete repeating task' : 'Edit repeating task'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, DateTime(0)),
            child: const Text('This task only'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, task.day),
            child: const Text('This and following tasks'),
          ),
          if (repo.today != task.day)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, repo.today),
              child: const Text('All upcoming tasks in the series'),
            ),
        ],
      ),
    );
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
