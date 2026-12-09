import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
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
    this.onToday = false,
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
  final bool onToday;
  final double? cardWidth;

  static const _counterWidth = 154.0;
  static const _limitWidth = 196.0;
  static const _inlineWithHandle = 192.0;
  static const minDesktopColumnWidth = _limitWidth + 174;

  bool get editable => tracker.covers(day) && !day.isAfter(today);

  @override
  Widget build(BuildContext context) {
    final value = data.value(tracker, day);
    final limit = data.goal(tracker, day)?.limit;
    final overLimit = limit != null && value is num && value > limit;
    final displayValue = trackerValue(context, tracker, value, limit: limit);
    final warningColor = Theme.of(context).colorScheme.error;
    final messenger = ScaffoldMessenger.of(context);
    Future<void> save(Object? next) =>
        saveChange(messenger, () => repository.setValue(tracker.id, day, next));
    final menu = [
      ...actions,
      if (editable &&
          !tracker.kind.checkable &&
          !(onToday && tracker.kind == TrackerKind.counter))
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
    Widget input(TrackerSnapshot snapshot, {TrackerValueLayout? layout}) =>
        TrackerValueInput(
          key: ValueKey((tracker.id, day)),
          tracker: tracker,
          value: snapshot.value(tracker, day),
          limit: snapshot.goal(tracker, day)?.limit,
          layout: layout,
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
              : displayValue,
          semanticsLabel: overLimit ? '$displayValue, over limit' : null,
          style: TextStyle(color: overLimit ? warningColor : secondary),
        ),
      );
    }
    Widget card(double availableWidth) {
      final kind = tracker.kind;
      final width = switch (kind) {
        TrackerKind.boolean => 44.0,
        TrackerKind.numeric => 124.0,
        TrackerKind.counter => _counterWidth,
        TrackerKind.limit => _limitWidth,
        TrackerKind.time => 103.0,
        TrackerKind.rating => 58.0,
        TrackerKind.duration => 78.0,
        TrackerKind.text => 228.0,
        _ => 148.0,
      };
      // Reserve space for the title, icon and both possible trailing actions.
      final reserve = switch (kind) {
        TrackerKind.counter when onToday =>
          70 + MediaQuery.textScalerOf(context).scale(56),
        TrackerKind.limit when handle != null => 174.0,
        _ => handle == null ? 154.0 : _inlineWithHandle,
      };
      final fits = availableWidth >= width + reserve;
      final hasProgress =
          kind == TrackerKind.rating || kind == TrackerKind.duration;
      final modal =
          (kind == TrackerKind.counter && onToday && !fits) ||
          (kind == TrackerKind.text && OdinLayout.windows && !fits) ||
          (compact &&
              !hasProgress &&
              kind != TrackerKind.boolean &&
              kind != TrackerKind.time &&
              (kind == TrackerKind.text || !fits));
      Widget openInput() => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 105),
        child: TextButton(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            foregroundColor: overLimit ? warningColor : null,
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
                  builder: (context, snapshot) => input(snapshot.data ?? data),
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
            value == null && limit == null ? 'Set value' : displayValue,
            semanticsLabel: overLimit ? '$displayValue, over limit' : null,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
      if (modal) {
        return TrackerCard(
          tracker: tracker,
          onTrackersPage: onTrackersPage,
          actions: trailing,
          control: openInput(),
        );
      }
      return input(
        data,
        layout: (control, progress, error) => TrackerCard(
          tracker: tracker,
          onTrackersPage: onTrackersPage,
          control: SizedBox(
            width: width.clamp(0, availableWidth - 22),
            child: control,
          ),
          actions: trailing,
          detail: error,
          progress: progress,
          stacked:
              !hasProgress &&
              !kind.checkable &&
              kind != TrackerKind.time &&
              !fits,
        ),
      );
    }

    if (cardWidth case final width?) return card(width);
    return LayoutBuilder(builder: (_, box) => card(box.maxWidth));
  }
}
