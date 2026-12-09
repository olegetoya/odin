import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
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

class TrackerPanel extends StatelessWidget {
  const TrackerPanel({
    required this.day,
    required this.today,
    required this.data,
    required this.repository,
    super.key,
  });

  final DateTime day;
  final DateTime today;
  final TrackerSnapshot data;
  final TrackerRepository repository;

  @override
  Widget build(BuildContext context) {
    final listed = data.trackers.where((tracker) => tracker.covers(day));
    return Panel(
      'Trackers',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (listed.isEmpty) const Text('No trackers for this date.'),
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
  final _cardKeys = <String, GlobalKey>{};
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

  void _reorder(String id, int index) =>
      runChange(context, () => repository.reorder(id, index));

  Widget _row(Tracker tracker, Widget? handle, {double? width}) => TrackerRow(
    key: ValueKey(tracker.id),
    tracker: tracker,
    day: widget.today,
    today: widget.today,
    data: widget.data,
    repository: repository,
    handle: handle,
    onTrackersPage: true,
    cardWidth: width,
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

  Widget _desktopGrid(List<Tracker> listed) => LayoutBuilder(
    builder: (context, box) {
      const gap = OdinLayout.gap;
      final columns =
          listed.length >= 6 &&
              box.maxWidth >= TrackerRow.minDesktopColumnWidth * 2 + gap
          ? 2
          : 1;
      final width = math.min(
        TrackerCard.maxDesktopWidth,
        (box.maxWidth - (columns - 1) * gap) / columns,
      );
      Widget card(int index) {
        final tracker = listed[index];
        return SizedBox(
          key: _cardKeys.putIfAbsent(tracker.id, GlobalKey.new),
          width: width,
          child: DragTarget<String>(
            onWillAcceptWithDetails: (details) =>
                details.data != tracker.id &&
                listed.any((t) => t.id == details.data),
            onAcceptWithDetails: (details) => _reorder(details.data, index),
            builder: (context, candidates, _) => DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                color: candidates.isEmpty
                    ? null
                    : Theme.of(context).colorScheme.primary,
              ),
              child: _row(
                tracker,
                listed.length <= 1
                    ? null
                    : Draggable<String>(
                        data: tracker.id,
                        maxSimultaneousDrags: 1,
                        feedback: Material(
                          color: raised,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: width),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(
                                tracker.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                        child: const Tooltip(
                          message: 'Drag to reorder',
                          child: SizedBox(
                            width: 28,
                            height: 48,
                            child: Icon(Icons.drag_handle, size: 20),
                          ),
                        ),
                      ),
                width: width,
              ),
            ),
          ),
        );
      }

      return Column(
        spacing: 4,
        children: [
          for (var start = 0; start < listed.length; start += columns)
            IntrinsicHeight(
              child: Row(
                spacing: gap,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (
                    var index = start;
                    index < math.min(start + columns, listed.length);
                    index++
                  )
                    card(index),
                ],
              ),
            ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    _cardKeys.removeWhere(
      (id, _) => !widget.data.trackers.any(
        (tracker) => tracker.id == id && tracker.archived == null,
      ),
    );
    final listed = widget.data.trackers
        .where((tracker) => (tracker.archived != null) == showArchived)
        .toList();
    return Column(
      spacing: 10,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: surface,
            border: Border.all(color: border),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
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
          ),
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
        else if (OdinLayout.windows)
          _desktopGrid(listed)
        else
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: (from, to) => _reorder(listed[from].id, to),
            children: [
              for (final (index, tracker) in listed.indexed)
                _row(tracker, ReorderHandle(index)),
            ],
          ),
      ],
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
