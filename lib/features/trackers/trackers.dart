import 'package:material_ui/material_ui.dart';

import '../../app/page_controls.dart';
import '../../app/entity_dialogs.dart';
import '../../app/obsidian.dart';
import '../../app/reorder_handle.dart';
import '../../app/undo.dart';
import 'tracker.dart';
import 'tracker_card.dart';
import 'tracker_editor.dart';
import 'tracker_icon_picker.dart';
import 'tracker_repository.dart';
import 'tracker_row.dart';
import 'tracker_value_input.dart';

class TrackersPage extends StatefulWidget {
  const TrackersPage(
    this.today,
    this.data,
    this.repository,
    this.openDay, {
    this.frame,
    super.key,
  });
  final DateTime today;
  final TrackerSnapshot data;
  final TrackerRepository repository;
  final ValueChanged<DateTime> openDay;

  final PageFrame? frame;

  @override
  State<TrackersPage> createState() => _TrackersPageState();
}

class _TrackersPageState extends State<TrackersPage> {
  bool showArchived = false;
  List<String>? draft;
  bool saving = false;
  TrackerRepository get repository => widget.repository;

  Future<void> _edit([Tracker? tracker]) async {
    final draft = await editTracker(
      context,
      widget.data,
      widget.today,
      tracker,
      repository,
    );
    if (!mounted || draft == null) return;
    await runChange(context, () => repository.create(draft));
  }

  void _cancel() => setState(() => draft = null);

  void _move(int from, int to) => setState(() {
    draft!.insert(to, draft!.removeAt(from));
  });

  Future<void> _save() async {
    final order = [...draft!];
    setState(() => saving = true);
    try {
      await repository.reorderActive(order);
      if (mounted) _cancel();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save tracker order.')),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget _row(Tracker tracker) => TrackerRow(
    key: ValueKey(tracker.id),
    tracker: tracker,
    day: widget.today,
    today: widget.today,
    data: widget.data,
    repository: repository,
    onTrackersPage: true,
    actions: [
      (label: 'Edit tracker', run: () => _edit(tracker)),
      (label: 'History', run: () => _history(tracker)),
      if (widget.data.durationSessions.containsKey(tracker.id))
        (
          label: 'Stop the stopwatch before archiving or deleting',
          run: () => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Use Stop to save the running session first.'),
            ),
          ),
        )
      else if (widget.data.wasUsed(tracker))
        (
          label: 'Archive',
          run: () => runChange(
            context,
            () => repository.archive(tracker.id),
            undo: (message: 'Tracker archived', restore: repository.undo),
          ),
        )
      else
        (label: 'Delete', run: () => _delete(tracker)),
    ],
  );

  Future<void> _delete(Tracker tracker) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final consequences = await repository.deletionConsequences(tracker);
      if (!mounted) return;
      final confirmed = await confirmEntityDeletion(
        context,
        entity: 'tracker',
        permanent: tracker.archived != null,
        consequences: consequences.isEmpty ? null : consequences.join('\n'),
      );
      if (!mounted || !confirmed) return;
      if (!await repository.delete(
        tracker.id,
        archived: tracker.archived != null,
      )) {
        throw StateError('The tracker changed before deletion.');
      }
    } catch (_) {
      if (messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not delete tracker. Try again.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = draft;
    final active = {
      for (final tracker in widget.data.trackers)
        if (tracker.archived == null) tracker.id: tracker,
    };
    final arranged = order?.where(active.containsKey).toList();
    final arranging = arranged != null;
    final archived = widget.data.trackers
        .where((tracker) => tracker.archived != null)
        .toList();
    return PageControls(
      frame: widget.frame,
      leading: AddPageItem('Add tracker', arranging ? null : _edit),
      customize: arranging
          ? null
          : () => setState(() => draft = active.keys.toList()),
      cancel: arranging && !saving ? _cancel : null,
      customizeLabel: 'Customize Trackers',
      body: Column(
        spacing: 10,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (arranging)
            CustomizeActions(
              'Customize Trackers',
              cancel: saving ? null : _cancel,
              done: saving ? null : _save,
            ),
          if (active.isEmpty)
            const Text('No active trackers.')
          else if (arranged == null)
            for (final tracker in active.values) _row(tracker)
          else
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: (from, to) {
                if (!saving) {
                  _move(
                    order!.indexOf(arranged[from]),
                    order.indexOf(arranged[to]),
                  );
                }
              },
              children: [
                for (final (index, id) in arranged.indexed)
                  TrackerCard(
                    key: ValueKey(id),
                    tracker: active[id]!,
                    onTrackersPage: true,
                    actions: ListOrderActions(
                      title: active[id]!.title,
                      index: index,
                      length: arranged.length,
                      onMove: saving
                          ? null
                          : (to) => _move(
                              order!.indexOf(id),
                              order.indexOf(arranged[to]),
                            ),
                    ),
                  ),
              ],
            ),
          ArchiveDisclosure(
            showArchived,
            toggle: () => setState(() => showArchived = !showArchived),
            content: Panel(
              'Archived trackers',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (archived.isEmpty) const Text('No archived trackers.'),
                  for (final tracker in archived)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: TrackerGlyph(tracker.icon),
                      title: Text(tracker.title),
                      subtitle: Text(
                        'Archived ${MaterialLocalizations.of(context).formatMediumDate(tracker.archived!)}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            onPressed: () => _history(tracker),
                            tooltip: 'History',
                            icon: const Icon(Icons.list),
                          ),
                          IconButton(
                            onPressed: () => runChange(
                              context,
                              () => repository.restore(tracker.id),
                            ),
                            tooltip: 'Restore',
                            icon: const Icon(Icons.unarchive_outlined),
                          ),
                          IconButton(
                            onPressed: () => _delete(tracker),
                            tooltip: 'Delete permanently',
                            color: Theme.of(context).colorScheme.error,
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                      onTap: () => _history(tracker),
                    ),
                ],
              ),
            ),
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
                          trackerValue(context, tracker, entry.value.value),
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
