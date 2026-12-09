import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';
import '../../app/layout.dart';

import '../../app/obsidian.dart';
import '../../app/reorder_handle.dart';
import '../../app/undo.dart';
import '../../core/day.dart';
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

  Future<void> move(BuildContext context, DateTime day, Set<String> ids) async {
    final target = await pickDay(
      context,
      localDay(day, 1),
      'Move tasks to',
      exclude: day,
      shortcutsFrom: repository.today,
    );
    if (!context.mounted || target == null || target == day) return;
    await run(
      context,
      () => repository.move(day, target, ids),
      undoMessage: ids.length == 1 ? 'Task moved' : 'Tasks moved',
    );
  }
}

class TaskPanel extends StatefulWidget {
  const TaskPanel(
    this.day,
    this.items,
    this.actions, {
    this.openCalendar,
    this.preview = false,
    super.key,
  });

  final VoidCallback? openCalendar;
  final bool preview;

  final DateTime day;
  final List<Task> items;
  final TaskActions actions;

  @override
  State<TaskPanel> createState() => _TaskPanelState();
}

class _TaskPanelState extends State<TaskPanel> {
  bool expanded = false;
  bool get compact => widget.openCalendar != null;
  bool selecting = false;
  final selected = <String>{};

  TaskRepository get repo => widget.actions.repository;
  DateTime get day => widget.day;

  Future<void> saveTask([Task? task]) async {
    final draft = await editTask(context, task);
    if (!mounted || draft == null) return;
    await widget.actions.run(
      context,
      () => task == null ? repo.add(day, [draft]) : repo.edit(task, draft),
    );
  }

  Future<void> quickAdd() async {
    final drafts = await quickAddTasks(context);
    if (mounted && drafts != null) {
      await widget.actions.run(
        context,
        () => repo.add(day, drafts),
        undoMessage: drafts.length > 1 ? 'Tasks added' : null,
      );
    }
  }

  Future<void> copyPlan() async {
    final source = await pickDay(
      context,
      localDay(day, -1),
      'Copy plan from',
      exclude: day,
    );
    if (!mounted || source == null) return;
    await widget.actions.run(context, () async {
      final result = await repo.copy(source, day);
      if (mounted && result == null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('No tasks on that date.')));
      }
      return result;
    }, undoMessage: 'Plan copied');
  }

  void endSelection() => setState(() {
    selecting = false;
    selected.clear();
  });

  @override
  Widget build(BuildContext context) {
    final items = displayTasks(widget.items);
    final active = items.where((task) => task.movedTo == null).toList();
    final complete = active.where((task) => task.done).toList();
    final limit = OdinLayout.todayLimit;
    if (items.length <= limit) expanded = false;
    final visible = items.take(
      (!compact && !widget.preview) || expanded || selecting
          ? items.length
          : limit,
    );
    final ordered = visible.where((task) => task.movedTo == null).toList();
    final moved = visible.where((task) => task.movedTo != null);
    final disclosure = TextButton(
      onPressed: () => setState(() => expanded = !expanded),
      child: Text(expanded ? 'Show less' : 'Show all tasks'),
    );
    if (compact) {
      return Panel(
        'Tasks',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (items.isEmpty) const Text('No tasks planned.'),
            for (final task in visible)
              if (task.movedTo == null) _row(task, 0) else _moved(task),
            if (items.length > limit) disclosure,
          ],
        ),
        detail: '${complete.length} / ${items.length}',
        titleAction: PopupMenuButton<String>(
          tooltip: 'Task actions',
          icon: const Icon(Icons.more_horiz),
          onSelected: (action) {
            switch (action) {
              case 'add':
                saveTask();
              case 'quick':
                quickAdd();
              case 'calendar':
                widget.openCalendar!();
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'add', child: Text('Add task')),
            PopupMenuItem(value: 'quick', child: Text('Quick add')),
            PopupMenuItem(value: 'calendar', child: Text('Open in Calendar')),
          ],
        ),
      );
    }
    final picked = active.where((task) => selected.contains(task.id)).toList();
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
                    () => selected.addAll(active.map((task) => task.id)),
                  ),
                  child: const Text('Select all'),
                ),
                TextButton(
                  onPressed: picked.isEmpty || picked.any((task) => task.done)
                      ? null
                      : () async {
                          await widget.actions.move(context, day, pickedIds);
                          if (mounted) endSelection();
                        },
                  child: const Text('Move selected'),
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
            )
          else
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: saveTask,
                  icon: const Icon(Icons.add),
                  label: const Text('Add task'),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Task actions',
                  onSelected: (action) {
                    switch (action) {
                      case 'quick':
                        quickAdd();
                      case 'copy':
                        copyPlan();
                      case 'select':
                        setState(() => selecting = true);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'quick',
                      child: Text('Quick add'),
                    ),
                    const PopupMenuItem(
                      value: 'copy',
                      child: Text('Copy plan'),
                    ),
                    if (active.isNotEmpty)
                      const PopupMenuItem(
                        value: 'select',
                        child: Text('Select tasks'),
                      ),
                  ],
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
                final remaining = [...active]..removeAt(from);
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
          for (final task in moved) _moved(task),
          if (widget.preview && !selecting && items.length > limit) disclosure,
        ],
      ),
      detail: '${complete.length} / ${items.length}',
    );
  }

  Widget _moved(Task task) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.event_repeat),
    title: Text(task.title, maxLines: compact ? 2 : null),
    subtitle: Text(
      'Moved to ${MaterialLocalizations.of(context).formatMediumDate(task.movedTo!)}',
    ),
  );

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
        maxLines: compact ? 2 : null,
        overflow: compact ? TextOverflow.ellipsis : null,
        style: TextStyle(
          decoration: task.done ? TextDecoration.lineThrough : null,
          color: task.done ? secondary : null,
        ),
      ),
      subtitle: start == null
          ? null
          : Text(
              [
                timeOfDay(start).format(context),
                if (reminder != null) '$reminder min before',
              ].join(' · '),
            ),
      onTap: selecting
          ? () => setState(() {
              if (!selected.add(task.id)) selected.remove(task.id);
            })
          : compact
          ? null
          : () => saveTask(task),
      trailing: selecting || compact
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
                      case 'move':
                        widget.actions.move(context, day, {task.id});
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
                    if (task.pending)
                      const PopupMenuItem(value: 'move', child: Text('Move')),
                    const PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
                ReorderHandle(index),
              ],
            ),
    );
  }
}
