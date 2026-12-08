import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/reorder_handle.dart';
import '../../app/undo.dart';
import 'day_conditions.dart';
import 'tracker.dart';
import 'tracker_editor.dart';
import 'tracker_repository.dart';
import 'tracker_row.dart';
import 'tracker_value_input.dart';

class TrackerPanel extends StatelessWidget {
  const TrackerPanel({
    required this.day,
    required this.today,
    required this.data,
    required this.repository,
    this.onToday = false,
    super.key,
  });

  final DateTime day;
  final DateTime today;
  final TrackerSnapshot data;
  final TrackerRepository repository;
  final bool onToday;

  @override
  Widget build(BuildContext context) {
    final listed = data.trackers.where(
      (tracker) =>
          tracker.covers(day) && (!onToday || tracker.archived == null),
    );
    return Panel(
      onToday ? 'Today’s trackers' : 'Trackers',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (onToday)
            IllnessFreezeControls(
              day: day,
              today: today,
              data: data,
              repository: repository,
            ),
          if (listed.isEmpty)
            Text(
              onToday ? 'No active trackers.' : 'No trackers for this date.',
            ),
          for (final tracker in listed)
            TrackerRow(
              key: ValueKey((tracker.id, day)),
              tracker: tracker,
              day: day,
              today: today,
              data: data,
              repository: repository,
            ),
        ],
      ),
    );
  }
}

class TrackersPage extends StatefulWidget {
  const TrackersPage(
    this.today,
    this.data,
    this.repository,
    this.openDay, {
    super.key,
  });
  final DateTime today;
  final TrackerSnapshot data;
  final TrackerRepository repository;
  final ValueChanged<DateTime> openDay;

  @override
  State<TrackersPage> createState() => _TrackersPageState();
}

class _TrackersPageState extends State<TrackersPage> {
  bool showArchived = false;
  TrackerRepository get repository => widget.repository;

  Future<void> _edit([Tracker? tracker]) async {
    final draft = await editTracker(
      context,
      widget.data,
      widget.today,
      tracker,
    );
    if (!mounted || draft == null) return;
    await runUndoableChange(
      context,
      tracker == null ? 'Tracker created' : 'Tracker updated',
      () => tracker == null
          ? repository.create(draft)
          : repository.edit(tracker.id, draft),
      repository.undo,
    );
  }

  @override
  Widget build(BuildContext context) {
    final listed = widget.data.trackers
        .where((tracker) => (tracker.archived != null) == showArchived)
        .toList();
    return Panel(
      showArchived ? 'Archived trackers' : 'Active trackers',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: _edit,
                icon: const Icon(Icons.add),
                label: const Text('Add tracker'),
              ),
              TextButton(
                onPressed: () => setState(() => showArchived = !showArchived),
                child: Text(showArchived ? 'Show active' : 'Show archived'),
              ),
            ],
          ),
          if (listed.isEmpty)
            Text(
              showArchived ? 'No archived trackers.' : 'No active trackers.',
            ),
          if (showArchived)
            for (final tracker in listed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(trackerIcons[tracker.icon]),
                title: Text(tracker.title),
                subtitle: Text(
                  'Archived ${MaterialLocalizations.of(context).formatMediumDate(tracker.archived!)}',
                ),
                trailing: IconButton(
                  onPressed: () => _history(tracker),
                  tooltip: 'History for ${tracker.title}',
                  icon: const Icon(Icons.history),
                ),
                onTap: () => _history(tracker),
              )
          else if (listed.isNotEmpty)
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: (from, to) => runUndoableChange(
                context,
                'Tracker order updated',
                () => repository.reorder(listed[from].id, to),
                repository.undo,
              ),
              children: [
                for (final (index, tracker) in listed.indexed)
                  TrackerRow(
                    key: ValueKey(tracker.id),
                    tracker: tracker,
                    day: widget.today,
                    today: widget.today,
                    data: widget.data,
                    repository: repository,
                    management: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PopupMenuButton<String>(
                          tooltip: 'Manage ${tracker.title}',
                          onSelected: (action) {
                            switch (action) {
                              case 'edit':
                                _edit(tracker);
                              case 'history':
                                _history(tracker);
                              case 'archive':
                                runUndoableChange(
                                  context,
                                  'Tracker archived',
                                  () => repository.archive(tracker.id),
                                  repository.undo,
                                );
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'edit',
                              child: Text('Edit tracker'),
                            ),
                            PopupMenuItem(
                              value: 'history',
                              child: Text('History'),
                            ),
                            PopupMenuItem(
                              value: 'archive',
                              child: Text('Archive tracker'),
                            ),
                          ],
                        ),
                        ReorderHandle(index),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _history(Tracker tracker) async {
    final entries =
        (widget.data.entries[tracker.id] ?? const <DateTime, TrackerEntry>{})
            .entries
            .toList()
          ..sort((a, b) => b.key.compareTo(a.key));
    final day = await showDialog<DateTime>(
      context: context,
      builder: (context) {
        final l = MaterialLocalizations.of(context);
        return AlertDialog(
          title: Text(tracker.title),
          content: SizedBox(
            width: 360,
            height: 300,
            child: entries.isEmpty
                ? const Text('No entries recorded.')
                : ListView.builder(
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l.formatMediumDate(entry.key)),
                        subtitle: Text(
                          [
                            trackerValue(context, tracker, entry.value.value),
                            if (entry.value.note != null) entry.value.note!,
                          ].join('\n'),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.pop(context, entry.key),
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
      },
    );
    if (mounted && day != null) widget.openDay(day);
  }
}
