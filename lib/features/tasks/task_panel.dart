import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';

import '../../app/obsidian.dart';
import '../../app/reorder_handle.dart';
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
    this.plan,
    this.range,
    this.openDay,
    super.key,
  });

  final bool preview;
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
  bool selecting = false;
  int pageSize = 50;
  final selected = <String>{};

  TaskRepository get repo => widget.actions.repository;
  DateTime get day => widget.day;

  Future<void> saveTask([Task? task]) => showTaskEditor(
    context,
    repo,
    day,
    task: task,
    range: task == null ? widget.range : null,
  );

  void endSelection() => setState(() {
    selecting = false;
    selected.clear();
  });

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
    final ordered = items
        .take(
          !widget.preview || expanded || selecting
              ? (range == null ? items.length : pageSize)
              : limit,
        )
        .toList();
    final disclosure = TextButton(
      onPressed: () => setState(() {
        expanded = !expanded;
        pageSize = 50;
      }),
      child: Text(expanded ? 'Show less' : 'Show all tasks'),
    );
    final picked = items.where((task) => selected.contains(task.id)).toList();
    final pickedIds = picked.map((task) => task.id).toSet();
    return Panel(
      'Tasks',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (selecting)
            Wrap(
              children: [
                TextButton(
                  onPressed: () => setState(
                    () => selected.addAll(items.map((task) => task.id)),
                  ),
                  child: const Text('Select all'),
                ),
                TextButton(
                  onPressed: picked.isEmpty
                      ? null
                      : () {
                          endSelection();
                          widget.actions.run(
                            context,
                            () => range == null
                                ? repo.delete(day, pickedIds)
                                : repo.deleteOccurrences(picked),
                            undoMessage: 'Tasks deleted',
                          );
                        },
                  child: const Text('Delete selected'),
                ),
                TextButton(
                  onPressed: endSelection,
                  child: const Text('Cancel'),
                ),
              ],
            ),
          if (items.isEmpty) const Text('No tasks planned.'),
          if (range != null && ordered.isNotEmpty) ...[
            for (final (index, task) in ordered.indexed) ...[
              if (index == 0 || ordered[index - 1].day != task.day)
                TextButton(
                  onPressed: () => widget.openDay?.call(task.day),
                  child: Text(
                    MaterialLocalizations.of(context).formatFullDate(task.day),
                  ),
                ),
              _row(task, index),
            ],
            if ((expanded || selecting) && ordered.length < items.length)
              TextButton(
                onPressed: () => setState(() => pageSize += 50),
                child: const Text('Show more tasks'),
              ),
          ],
          if (range == null && ordered.isNotEmpty)
            ReorderableListView(
              primary: false,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: (from, to) {
                final task = ordered[from];
                final remaining = [...ordered]..removeAt(from);
                final index = remaining
                    .take(to)
                    .where(
                      (item) =>
                          item.done == task.done &&
                          item.startMinute == task.startMinute,
                    )
                    .length;
                widget.actions.run(
                  context,
                  () => repo.reorder(day, task.id, index, sameStart: true),
                );
              },
              children: [
                for (final (index, task) in ordered.indexed) _row(task, index),
              ],
            ),
          if (widget.preview && !selecting && items.length > limit) disclosure,
        ],
      ),
      detail: range != null && range.start.isAfter(repo.today)
          ? '${items.length} planned'
          : '$complete / ${items.length}',
      trailingTitleAction: true,
      titleAction: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (items.isNotEmpty && !selecting)
            IconButton(
              tooltip: 'Select tasks',
              onPressed: () => setState(() => selecting = true),
              icon: const Icon(Icons.checklist),
            ),
          AddTaskButton(saveTask),
        ],
      ),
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

  Widget _row(Task task, int index) {
    final start = task.startMinute;
    final reminder = task.reminderMinutes;
    final conflicts = _conflicts(task);
    return ListTile(
      key: ValueKey(task.id),
      contentPadding: EdgeInsets.zero,
      minLeadingWidth: 0,
      horizontalTitleGap: 4,
      leading: Checkbox(
        semanticLabel: selecting
            ? 'Select ${task.title}'
            : 'Complete ${task.title}',
        value: selecting ? selected.contains(task.id) : task.done,
        onChanged: (value) {
          if (selecting) {
            setState(
              () => value! ? selected.add(task.id) : selected.remove(task.id),
            );
          } else {
            widget.actions.run(context, () => repo.complete(task, value!));
          }
        },
      ),
      title: Text(
        task.title,
        maxLines: widget.preview ? 2 : null,
        overflow: widget.preview ? TextOverflow.ellipsis : null,
        style: TextStyle(
          decoration: task.done ? TextDecoration.lineThrough : null,
          color: task.done ? secondary : null,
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
      onTap: selecting
          ? () => setState(() {
              if (!selected.add(task.id)) selected.remove(task.id);
            })
          : () => _actOnTask(task, deleting: false),
      trailing: selecting
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PopupMenuButton<String>(
                  tooltip: 'Actions for ${task.title}',
                  onSelected: (action) {
                    switch (action) {
                      case 'edit':
                        _actOnTask(task, deleting: false);
                      case 'delete':
                        _actOnTask(task, deleting: true);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'edit', child: Text('Edit')),
                    const PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
                if (widget.range == null) ReorderHandle(index),
              ],
            ),
    );
  }
}
