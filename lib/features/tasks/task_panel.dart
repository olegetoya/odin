import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';

import '../../app/obsidian.dart';
import '../../app/reorder_handle.dart';
import '../../app/undo.dart';
import 'task.dart';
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
    super.key,
  });

  final bool preview;

  final DateTime day;
  final List<Task> items;
  final TaskActions actions;

  @override
  State<TaskPanel> createState() => _TaskPanelState();
}

class _TaskPanelState extends State<TaskPanel> {
  bool expanded = false;
  bool selecting = false;
  final selected = <String>{};

  TaskRepository get repo => widget.actions.repository;
  DateTime get day => widget.day;

  Future<void> saveTask([Task? task]) =>
      showTaskEditor(context, repo, day, task: task);

  void endSelection() => setState(() {
    selecting = false;
    selected.clear();
  });

  @override
  Widget build(BuildContext context) {
    final items = displayTasks(widget.items);
    final complete = items.where((task) => task.done).length;
    final limit = OdinLayout.todayLimit;
    if (items.length <= limit) expanded = false;
    final ordered = items
        .take(!widget.preview || expanded || selecting ? items.length : limit)
        .toList();
    final disclosure = TextButton(
      onPressed: () => setState(() => expanded = !expanded),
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
                            () => repo.delete(day, pickedIds),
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
          if (ordered.isNotEmpty)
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
      detail: '$complete / ${items.length}',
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

  Widget _row(Task task, int index) {
    final start = task.startMinute;
    final reminder = task.reminderMinutes;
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
      subtitle: start == null
          ? null
          : Text(
              [
                formatTaskTime(
                  context,
                  start,
                  task.endMinute,
                  task.endsNextDay,
                ),
                if (reminder != null) '$reminder min before',
              ].join(' · '),
            ),
      onTap: selecting
          ? () => setState(() {
              if (!selected.add(task.id)) selected.remove(task.id);
            })
          : () => saveTask(task),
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
                        saveTask(task);
                      case 'delete':
                        widget.actions.run(
                          context,
                          () => repo.delete(day, {task.id}),
                          undoMessage: 'Task deleted',
                        );
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'edit', child: Text('Edit')),
                    const PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
                ReorderHandle(index),
              ],
            ),
    );
  }
}
