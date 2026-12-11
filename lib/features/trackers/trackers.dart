import 'package:material_ui/material_ui.dart';

import '../../app/page_controls.dart';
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
    );
    if (!mounted || draft == null) return;
    await runChange(
      context,
      () => tracker == null
          ? repository.create(draft)
          : repository.edit(tracker.id, draft),
    );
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
      (
        label: 'Archive tracker',
        run: () => runChange(
          context,
          () => repository.archive(tracker.id),
          undo: (message: 'Tracker archived', restore: repository.undo),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final order = draft;
    final active = {
      for (final tracker in widget.data.trackers)
        if (tracker.archived == null) tracker.id: tracker,
    };
    final arranged = order?.where(active.containsKey).toList();
    final arranging = arranged != null;
    final listed = widget.data.trackers
        .where((tracker) => (tracker.archived != null) == showArchived)
        .toList();
    return PageControls(
      frame: widget.frame,
      leading: AddPageItem('Add tracker', arranging ? null : _edit),
      customize: showArchived || arranging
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
          ArchiveSwitch(
            showArchived,
            toggle: arranging
                ? null
                : () => setState(() => showArchived = !showArchived),
          ),
          if (showArchived)
            Panel(
              'Archived trackers',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (listed.isEmpty) const Text('No archived trackers.'),
                  for (final tracker in listed)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: TrackerGlyph(tracker.icon),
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
                    ),
                ],
              ),
            )
          else if (listed.isEmpty)
            const Text('No active trackers.')
          else if (arranged == null)
            for (final tracker in listed) _row(tracker)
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
                    actions: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Move ${active[id]!.title} earlier',
                          onPressed: saving || index == 0
                              ? null
                              : () => _move(
                                  order!.indexOf(id),
                                  order.indexOf(arranged[index - 1]),
                                ),
                          icon: const Icon(Icons.arrow_upward, size: 18),
                        ),
                        IconButton(
                          tooltip: 'Move ${active[id]!.title} later',
                          onPressed: saving || index + 1 == arranged.length
                              ? null
                              : () => _move(
                                  order!.indexOf(id),
                                  order.indexOf(arranged[index + 1]),
                                ),
                          icon: const Icon(Icons.arrow_downward, size: 18),
                        ),
                        if (!saving && arranged.length > 1)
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
