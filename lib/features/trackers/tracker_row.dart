import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/undo.dart';
import 'habit_line.dart';
import 'tracker.dart';
import 'tracker_card.dart';
import 'tracker_repository.dart';
import 'tracker_value_input.dart';

typedef TrackerAction = ({String label, VoidCallback run});

class TrackerRow extends StatelessWidget {
  const TrackerRow({
    required this.tracker,
    required this.day,
    required this.today,
    required this.data,
    required this.repository,
    this.compact = false,
    this.showHabitStats = true,
    this.actions = const [],
    this.handle,
    this.onTrackersPage = false,
    this.cardWidth,
    super.key,
  });

  final Tracker tracker;
  final DateTime day, today;
  final TrackerSnapshot data;
  final TrackerRepository repository;
  final bool compact;
  final bool showHabitStats;
  final List<TrackerAction> actions;
  final Widget? handle;
  final bool onTrackersPage;
  final double? cardWidth;

  static const _counterWidth = 178.0;
  static const _inlineWithHandle = 192.0;
  static const minDesktopColumnWidth = _counterWidth + _inlineWithHandle;

  bool get editable => tracker.covers(day) && !day.isAfter(today);

  @override
  Widget build(BuildContext context) {
    final value = data.value(tracker, day);
    final messenger = ScaffoldMessenger.of(context);
    Future<void> save(Object? next) =>
        saveChange(messenger, () => repository.setValue(tracker.id, day, next));
    final menu = [
      ...actions,
      if (editable && !tracker.kind.checkable)
        (
          label: 'Clear value',
          run: () => saveChange(
            messenger,
            () => repository.setValue(tracker.id, day, null),
            undo: (message: 'Value cleared', restore: repository.undo),
          ),
        ),
    ];
    final trailing = menu.isEmpty && handle == null
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (menu.isNotEmpty)
                PopupMenuButton<int>(
                  tooltip: actions.isEmpty
                      ? 'Value actions for ${tracker.title}'
                      : 'Manage ${tracker.title}',
                  itemBuilder: (_) => [
                    for (final (i, item) in menu.indexed)
                      PopupMenuItem(
                        value: i,
                        enabled: item.label != 'Clear value' || value != null,
                        child: Text(item.label),
                      ),
                  ],
                  onSelected: (index) => menu[index].run(),
                ),
              ?handle,
            ],
          );
    if (tracker.kind.habit) {
      return HabitLine(
        tracker: tracker,
        day: day,
        today: today,
        data: data,
        repository: repository,
        management: trailing,
        compact: compact || !showHabitStats,
        onTrackersPage: onTrackersPage,
      );
    }
    Widget input(TrackerSnapshot snapshot) => TrackerValueInput(
      key: ValueKey((tracker.id, day)),
      tracker: tracker,
      value: snapshot.value(tracker, day),
      limit: snapshot.goal(tracker, day)?.limit,
      onSave: save,
      onToggle: () =>
          saveChange(messenger, () => repository.toggle(tracker.id, day)),
      onAdjust: (delta) => saveChange(
        messenger,
        () => repository.increment(tracker.id, day, delta),
      ),
    );
    if (!editable) {
      return TrackerCard(
        tracker: tracker,
        onTrackersPage: onTrackersPage,
        actions: trailing,
        detail: Text(
          !tracker.covers(day)
              ? 'Starts ${MaterialLocalizations.of(context).formatMediumDate(tracker.start)}'
              : trackerValue(context, tracker, value),
          style: const TextStyle(color: secondary),
        ),
      );
    }
    Widget card(double availableWidth) {
      final kind = tracker.kind;
      final width = switch (kind) {
        TrackerKind.boolean => 44.0,
        TrackerKind.numeric => 124.0,
        TrackerKind.counter || TrackerKind.limit => _counterWidth,
        TrackerKind.time => 103.0,
        TrackerKind.rating => 188.0,
        TrackerKind.duration || TrackerKind.text => 228.0,
        _ => 148.0,
      };
      // Reserve space for the title, icon and both possible trailing actions.
      final fits =
          availableWidth >= width + (handle == null ? 154 : _inlineWithHandle);
      final modal =
          compact &&
          kind != TrackerKind.boolean &&
          kind != TrackerKind.time &&
          (kind == TrackerKind.text || !fits);
      final control = modal
          ? ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 105),
              child: TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                ),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(tracker.title),
                    scrollable: true,
                    content: SizedBox(
                      width: 290,
                      child: StreamBuilder(
                        stream: repository.watch(),
                        initialData: data,
                        builder: (context, snapshot) =>
                            input(snapshot.data ?? data),
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Done'),
                      ),
                    ],
                  ),
                ),
                child: Text(
                  value == null
                      ? 'Set value'
                      : trackerValue(context, tracker, value),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
          : SizedBox(
              width: width.clamp(0, availableWidth - 22),
              child: input(data),
            );
      return TrackerCard(
        tracker: tracker,
        onTrackersPage: onTrackersPage,
        control: control,
        actions: trailing,
        stacked: !modal && !kind.checkable && kind != TrackerKind.time && !fits,
      );
    }

    if (cardWidth case final width?) return card(width);
    return LayoutBuilder(builder: (_, box) => card(box.maxWidth));
  }
}
