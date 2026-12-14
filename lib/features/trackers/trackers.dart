import '../../app/adaptive_card_layout.dart';
import '../../app/layout_card_actions.dart';

import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';
import '../../app/date_time.dart';
import '../../core/day.dart';

import '../../app/page_controls.dart';
import '../../app/entity_dialogs.dart';
import '../../app/obsidian.dart';
import '../../app/undo.dart';
import 'tracker.dart';
import 'tracker_editor.dart';
import 'tracker_icon_picker.dart';
import 'tracker_repository.dart';
import 'tracker_row.dart';

class TrackersPage extends StatefulWidget {
  const TrackersPage(
    this.today,
    this.data,
    this.repository, {
    this.selectedDay,
    this.onDayChanged,
    this.frame,
    super.key,
  });
  final DateTime today;
  final TrackerSnapshot data;
  final TrackerRepository repository;
  final DateTime? selectedDay;
  final ValueChanged<DateTime?>? onDayChanged;

  final PageFrame? frame;

  @override
  State<TrackersPage> createState() => _TrackersPageState();
}

class _TrackersPageState extends State<TrackersPage> {
  bool showArchived = false;
  List<String>? draft;
  bool saving = false;
  final pending = <String, (Tracker, List<String>?)>{};
  final reset =
      LayoutDraft<
        ({List<String> order, Map<String, (Tracker, List<String>?)> pending})
      >();

  TrackerRepository get repository => widget.repository;

  DateTime? _localSelection;
  DateTime get day => widget.selectedDay ?? _localSelection ?? widget.today;

  void _select(DateTime date) {
    final selection = date == widget.today ? null : date;
    if (widget.onDayChanged case final change?) {
      change(selection);
    } else {
      setState(() => _localSelection = selection);
    }
  }

  Future<void> _jump() async {
    final result = await pickDay(
      context,
      day,
      'Go to date',
      latest: widget.today,
      todayShortcut: widget.today,
    );
    if (mounted && result != null) _select(result);
  }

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

  void _cancel() => setState(() {
    draft = null;
    pending.clear();
    reset.clear();
  });

  void _begin() => setState(
    () => draft = [
      for (final tracker in widget.data.trackers)
        if (tracker.archived == null) tracker.id,
    ],
  );

  Future<void> _resetLayout() async {
    final session = draft;
    try {
      final order = await repository.defaultActiveOrder();
      if (!mounted || saving || session == null || !identical(session, draft)) {
        return;
      }
      setState(() {
        reset.reset((order: [...session], pending: {...pending}));
        draft = order;
        pending.clear();
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not reset tracker order.')),
        );
      }
    }
  }

  Future<void> _save() async {
    final order = [...draft!];
    final offerResetUndo = reset.canUndoReset && pending.isEmpty;
    setState(() => saving = true);
    try {
      final operation = await repository.db.transaction(() async {
        for (final (tracker, confirmation) in pending.values) {
          if (confirmation == null) {
            if (await repository.archive(tracker.id) == null) {
              throw StateError('The tracker changed before archiving.');
            }
          } else if (!await repository.delete(
            tracker.id,
            archived: false,
            confirmedConsequences: confirmation,
          )) {
            throw StateError('The tracker changed before deletion.');
          }
        }
        return repository.reorderActive(order);
      });
      if (mounted) {
        _cancel();
        if (offerResetUndo && operation != null) {
          await offerCreationUndo(
            context,
            'Layout reset',
            () => draft != null
                ? Future.value(false)
                : repository.undo(operation),
          );
        }
      }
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
    key: ValueKey((tracker.id, day)),
    tracker: tracker,
    day: day,
    today: widget.today,
    data: widget.data,
    repository: repository,
    onTrackersPage: true,
    actions: [
      (label: 'Edit tracker', run: () => _edit(tracker)),
      (label: 'History', run: () => _history(tracker)),
      if (tracker.archived != null) ...[
        (
          label: 'Restore',
          run: () => runChange(context, () => repository.restore(tracker.id)),
        ),
        (label: 'Delete permanently', run: () => _delete(tracker)),
      ] else if (widget.data.durationSessions.containsKey(tracker.id))
        (
          label: 'Stop the stopwatch before archiving or deleting',
          run: () => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Use Stop to save the running session first.'),
            ),
          ),
        )
      else ...[
        (
          label: 'Archive',
          run: () => runChange(
            context,
            () => repository.archive(tracker.id),
            undo: (message: 'Tracker archived', restore: repository.undo),
          ),
        ),
        (label: 'Delete', run: () => _delete(tracker)),
      ],
    ],
  );

  void _manage(Tracker tracker, LayoutEntityAction action) {
    if (widget.data.durationSessions.containsKey(tracker.id)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Use Stop to save the running session first.'),
        ),
      );
      return;
    }
    if (action == LayoutEntityAction.delete) {
      _delete(tracker, defer: true);
    } else {
      setState(() => pending[tracker.id] = (tracker, null));
    }
  }

  Future<void> _delete(Tracker tracker, {bool defer = false}) async {
    final messenger = ScaffoldMessenger.of(context);
    final session = draft;
    try {
      final consequences = await repository.deletionConsequences(tracker);
      if (!mounted) return;
      final confirmed = await confirmEntityDeletion(
        context,
        entity: 'tracker',
        permanent: tracker.archived != null,
        consequences: consequences.isEmpty ? null : consequences.join('\n'),
      );
      if (!mounted || !confirmed || session != draft) return;
      if (defer) {
        setState(() => pending[tracker.id] = (tracker, consequences));
        return;
      }
      if (!await repository.delete(
        tracker.id,
        archived: tracker.archived != null,
        confirmedConsequences: consequences,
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
    final arranged = order
        ?.where((id) => active.containsKey(id) && !pending.containsKey(id))
        .toList();
    final arranging = arranged != null;
    final archived = widget.data.trackers
        .where((tracker) => tracker.archived != null)
        .toList();
    final visible = day == widget.today
        ? active.values
        : widget.data.trackers.where((tracker) => tracker.covers(day));
    final date = MaterialLocalizations.of(context).formatFullDate(day);
    final scheme = Theme.of(context).colorScheme;
    final past = day.isBefore(widget.today);
    final dateInk = contrast(scheme.primary, context.odin.surface) >= 4.5
        ? scheme.primary
        : scheme.onSurface;
    return PageControls(
      frame: widget.frame,
      leading: AddPageItem('Add tracker', arranging ? null : _edit),
      customize: arranging ? null : _begin,
      cancel: arranging && !saving ? _cancel : null,
      customizeLabel: 'Customize Trackers',
      editing: arranged != null,
      done: arranged == null || saving ? null : _save,
      body: Column(
        spacing: 10,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (arranging)
            CustomizeActions(
              options: [
                CustomizeButton(
                  'Reset to default',
                  saving ? null : _resetLayout,
                ),
                if (reset.canUndoReset)
                  CustomizeButton(
                    'Undo reset',
                    saving
                        ? null
                        : () => setState(() {
                            final snapshot = reset.undoReset()!;
                            draft = snapshot.order;
                            pending
                              ..clear()
                              ..addAll(snapshot.pending);
                          }),
                  ),
              ],
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: context.odin.surface,
              border: Border.all(color: context.odin.border),
              borderRadius: BorderRadius.circular(4),
            ),
            child: _DateNavigation(
              previousLabel: 'Previous day',
              nextLabel: 'Next day',
              hideDisabledNext: true,
              label: date,
              semanticsLabel: past ? 'Past date, $date' : null,
              color: past ? dateInk : null,
              previous: arranging || day == DateTime(1)
                  ? null
                  : () => _select(localDay(day, -1)),
              next: !arranging && past ? () => _select(localDay(day, 1)) : null,
              jump: arranging ? null : _jump,
            ),
          ),
          if (arranging ? arranged.isEmpty : visible.isEmpty)
            Text(
              arranging || !past
                  ? 'No active trackers.'
                  : 'No trackers for this date.',
            )
          else
            AdaptiveCardLayout(
              [
                for (final tracker
                    in arranged == null
                        ? visible
                        : arranged.map((id) => active[id]!))
                  LayoutCard(
                    id: (kind: CardKind.tracker, value: tracker.id),
                    title: tracker.title,
                    editable: tracker.archived == null,
                    child: _row(tracker),
                    action: layoutManagement(
                      (action) => _manage(tracker, action),
                    ),
                  ),
              ],
              editing: arranging,
              enabled: !saving,
              enter: _begin,
              reorder: (ids) => setState(() {
                final ordered = ids.map((id) => id.value).iterator;
                final visible = ids.map((id) => id.value).toSet();
                draft = [
                  for (final id in order!)
                    if (visible.contains(id) && ordered.moveNext())
                      ordered.current
                    else
                      id,
                ];
              }),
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

  Future<void> _history(Tracker tracker) => showDialog<void>(
    context: context,
    builder: (_) => ScaffoldMessenger(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: false,
        body: _TrackerHistory(
          tracker: tracker,
          repository: repository,
          initialData: widget.data,
          today: widget.today,
          selected: day,
        ),
      ),
    ),
  );
}

class _DateNavigation extends StatelessWidget {
  const _DateNavigation({
    required this.previousLabel,
    required this.nextLabel,
    required this.label,
    required this.previous,
    required this.next,
    required this.jump,
    this.color,
    this.semanticsLabel,
    this.hideDisabledNext = false,
  });

  final String previousLabel, nextLabel, label;
  final VoidCallback? previous, next, jump;
  final Color? color;
  final String? semanticsLabel;
  final bool hideDisabledNext;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: previousLabel,
        onPressed: previous,
        icon: const Icon(Icons.chevron_left),
      ),
      Expanded(
        child: Text(
          label,
          textAlign: TextAlign.center,
          semanticsLabel: semanticsLabel,
          style: TextStyle(fontWeight: FontWeight.w600, color: color),
        ),
      ),
      Visibility(
        visible: !hideDisabledNext || next != null,
        maintainState: true,
        maintainAnimation: true,
        maintainSize: true,
        child: IconButton(
          tooltip: nextLabel,
          onPressed: next,
          icon: const Icon(Icons.chevron_right),
        ),
      ),
      IconButton(
        tooltip: 'Go to date',
        onPressed: jump,
        color: Theme.of(context).textButtonTheme.style?.foregroundColor
            ?.resolve({}),
        icon: const Icon(Icons.calendar_today_outlined),
      ),
    ],
  );
}

class _TrackerHistory extends StatefulWidget {
  const _TrackerHistory({
    required this.tracker,
    required this.repository,
    required this.initialData,
    required this.today,
    required this.selected,
  });

  final Tracker tracker;
  final TrackerRepository repository;
  final TrackerSnapshot initialData;
  final DateTime today, selected;

  @override
  State<_TrackerHistory> createState() => _TrackerHistoryState();
}

class _TrackerHistoryState extends State<_TrackerHistory> {
  late final _updates = widget.repository.watch();
  late DateTime _end = _initialEnd();

  DateTime _last(Tracker tracker) {
    final archived = tracker.archived;
    return archived != null && archived.isBefore(widget.today)
        ? archived
        : widget.today;
  }

  DateTime _initialEnd() {
    final tracker = widget.tracker;
    final last = _last(tracker);
    if (tracker.start.isAfter(last)) return last;
    final selected = widget.selected;
    final end = selected.isAfter(last)
        ? last
        : selected.isBefore(tracker.start)
        ? tracker.start
        : selected;
    for (final gap in tracker.archiveGaps) {
      if (end.isAfter(gap.archived) && end.isBefore(gap.restored)) {
        return gap.archived;
      }
    }
    return end;
  }

  Future<void> _jump(Tracker tracker, DateTime end, DateTime last) async {
    final date = await pickDay(
      context,
      end,
      'Go to date',
      earliest: tracker.start,
      latest: last,
      selectable: tracker.covers,
      todayShortcut: widget.today,
    );
    if (mounted && date != null) setState(() => _end = date);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<TrackerSnapshot>(
    stream: _updates,
    initialData: widget.initialData,
    builder: (context, snapshot) {
      final data = snapshot.data ?? widget.initialData;
      final tracker = data.trackers
          .where((item) => item.id == widget.tracker.id)
          .firstOrNull;
      final last = tracker == null ? widget.today : _last(tracker);
      final end = _end.isAfter(last) ? last : _end;
      final pageStart = localDay(_end, -6);
      final first = tracker == null || pageStart.isAfter(end)
          ? end
          : pageStart.isBefore(tracker.start) && !tracker.start.isAfter(end)
          ? tracker.start
          : pageStart;
      final eligible = tracker != null && !tracker.start.isAfter(last);
      final dates = [
        if (eligible)
          for (var offset = 0; offset < 7; offset++)
            if (localDay(_end, -offset) case final day
                when !day.isAfter(last) && tracker.covers(day))
              day,
      ];
      final l = MaterialLocalizations.of(context);
      final weekday = DateFormat.EEEE(
        Localizations.localeOf(context).toLanguageTag(),
      );
      final format = l.formatCompactDate;
      final contentWidth = math.min(
        360.0,
        MediaQuery.sizeOf(context).width - odinEditorInsets.horizontal - 48,
      );
      final controlWidth = math.max(0.0, contentWidth * .53);
      return AlertDialog(
        shape: odinEditorShape,
        insetPadding: odinEditorInsets,
        scrollable: true,
        title: Text(tracker?.title ?? widget.tracker.title),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DateNavigation(
                previousLabel: 'Previous seven days',
                nextLabel: 'Next seven days',
                label: formatDateSpan(l, (start: first, end: end)),
                previous: eligible && first.isAfter(tracker.start)
                    ? () => setState(() => _end = localDay(_end, -7))
                    : null,
                next: eligible && end.isBefore(last)
                    ? () => setState(() => _end = localDay(_end, 7))
                    : null,
                jump: eligible ? () => _jump(tracker, end, last) : null,
              ),
              if (dates.isEmpty) const Text('No applicable dates.'),
              for (final (index, date) in dates.indexed) ...[
                if (index != 0) const Divider(height: 1),
                Padding(
                  key: ValueKey(date),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              date == widget.today
                                  ? 'Today'
                                  : weekday.format(date),
                            ),
                            Text(
                              format(date),
                              style: TextStyle(color: context.odin.secondary),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: controlWidth,
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TrackerRow(
                            key: ValueKey((tracker!.id, date)),
                            tracker: tracker,
                            day: date,
                            today: widget.today,
                            data: data,
                            repository: widget.repository,
                            valueOnly: true,
                            cardWidth: controlWidth,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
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
}
