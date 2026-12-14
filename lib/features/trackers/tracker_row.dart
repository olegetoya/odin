import '../../app/adaptive_card_layout.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../app/undo.dart';
import '../../core/day.dart';
import 'habit_line.dart';
import 'tracker.dart';
import 'tracker_card.dart';
import 'tracker_repository.dart';
import 'tracker_time_control.dart';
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
    this.valueOnly = false,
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
  final bool valueOnly;

  static const _counterWidth = 154.0;
  static const _limitWidth = 196.0;
  static const _inlineWithHandle = 192.0;

  bool get editable => tracker.covers(day) && !day.isAfter(today);

  @override
  Widget build(BuildContext context) {
    final value = data.value(tracker, day);
    final limit = data.goal(tracker, day)?.limit;
    final overLimit = limit != null && value is num && value > limit;
    final displayValue = trackerValue(context, tracker, value, limit: limit);
    final warningColor = Theme.of(context).colorScheme.error;
    final messenger = ScaffoldMessenger.of(context);
    Future<void> save(Object? next) => saveChange(
      messenger,
      () => repository.setValue(tracker.id, day, next),
      undo: next == null && !tracker.kind.checkable
          ? (message: 'Value cleared', restore: repository.undo)
          : null,
    );
    final menu = actions;
    final normal = menu.isEmpty && handle == null
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (menu.isNotEmpty)
                PopupMenuButton<int>(
                  tooltip: 'Manage ${tracker.title}',
                  itemBuilder: (_) => [
                    for (final (i, item) in menu.indexed)
                      PopupMenuItem(
                        value: i,
                        child: Text(
                          item.label,
                          style: item.label.startsWith('Delete')
                              ? TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                )
                              : null,
                        ),
                      ),
                  ],
                  onSelected: (index) => menu[index].run(),
                ),
              ?handle,
            ],
          );
    final slot = LayoutCardControls.of(context);
    final trailing = slot?.actionWidth == null
        ? normal
        : SizedBox(
            width: slot!.actionWidth,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: slot.editing ? slot.controls : normal,
            ),
          );
    if (tracker.kind.habit) {
      if (valueOnly) {
        final date = MaterialLocalizations.of(context).formatFullDate(day);
        return habitCheckbox(
          context,
          tracker,
          day,
          today,
          data,
          repository,
          semanticLabel: 'Complete ${tracker.title}, $date',
        );
      }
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
    if (tracker.kind == TrackerKind.time ||
        tracker.kind == TrackerKind.duration) {
      final duration = tracker.kind == TrackerKind.duration;
      final running = data.durationSessions[tracker.id];
      final session = localDay(day) == localDay(today) ? running : null;
      final primary = TrackerTimeControl(
        duration: duration,
        value: value as int?,
        label: value == null
            ? (duration ? 'Set duration' : 'Set time')
            : displayValue,
        onSave: editable && running == null ? save : null,
        elapsed: session == null
            ? null
            : StopwatchLabel(tracker.id, session, repository),
      );
      if (valueOnly) return primary;
      final holder = day.isBefore(tracker.start) && session == null
          ? Tooltip(
              message:
                  'Starts ${MaterialLocalizations.of(context).formatMediumDate(tracker.start)}',
              child: primary,
            )
          : primary;
      final control = duration
          ? Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                DurationQuickAction(
                  trackerId: tracker.id,
                  day: day,
                  repository: repository,
                  canStart:
                      editable &&
                      tracker.archived == null &&
                      localDay(day) == localDay(today),
                  session: session,
                ),
                holder,
              ],
            )
          : holder;
      Widget timeCard({bool actionsBelow = false}) => TrackerCard(
        tracker: tracker,
        onTrackersPage: onTrackersPage,
        actions: trailing,
        actionsBelow: actionsBelow,
        control: control,
      );
      if (!duration || trailing == null || OdinLayout.windows) {
        return timeCard();
      }
      return LayoutBuilder(
        builder: (_, box) => timeCard(actionsBelow: box.maxWidth < 300),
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
    if (valueOnly) {
      final minimum = switch (tracker.kind) {
        TrackerKind.counter || TrackerKind.limit => minimumStepperWidth(
          context,
          tracker,
          value as num?,
          limit,
        ),
        TrackerKind.numeric => 124.0,
        TrackerKind.rating => 120.0,
        _ => 48.0,
      };
      return cardWidth != null && cardWidth! < minimum
          ? openInput()
          : input(data);
    }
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
          style: TextStyle(
            color: overLimit ? warningColor : context.odin.secondary,
          ),
        ),
      );
    }
    Widget card(double availableWidth) {
      final kind = tracker.kind;
      if (!OdinLayout.windows &&
          (kind == TrackerKind.counter || kind == TrackerKind.limit)) {
        const cardRoom =
            TrackerCard.horizontalInsets +
            TrackerCard.iconWidth +
            2 * TrackerCard.rowGap;
        const titleMinimum = 24.0;
        const titlePreferred = 48.0;
        final minimum = minimumStepperWidth(
          context,
          tracker,
          value as num?,
          limit,
        );
        final preferred = kind == TrackerKind.limit ? 184.0 : _counterWidth;
        final actionsRoom = trailing == null
            ? 0.0
            : TrackerCard.rowGap +
                  (menu.isEmpty ? 0 : 48) +
                  (handle == null ? 0 : 32);
        final actionsBelow =
            trailing != null &&
            availableWidth < cardRoom + actionsRoom + titleMinimum + minimum;
        final inlineRoom =
            availableWidth - cardRoom - (actionsBelow ? 0 : actionsRoom);
        final stacked = inlineRoom < minimum + titleMinimum;
        final capacity = stacked
            ? availableWidth - TrackerCard.horizontalInsets
            : inlineRoom - titleMinimum;
        final controlWidth = math.max(
          minimum,
          math.min(preferred, inlineRoom - titlePreferred),
        );
        return input(
          data,
          layout: (control, progress, error) => TrackerCard(
            tracker: tracker,
            onTrackersPage: onTrackersPage,
            control: SizedBox(
              width: controlWidth.clamp(0.0, math.max(0.0, capacity)),
              child: control,
            ),
            actions: trailing,
            actionsBelow: actionsBelow,
            detail: error,
            stacked: stacked,
          ),
        );
      }
      final width = switch (kind) {
        TrackerKind.numeric => 124.0,
        TrackerKind.counter => _counterWidth,
        TrackerKind.limit => _limitWidth,
        TrackerKind.rating => 58.0,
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
      final hasProgress = kind == TrackerKind.rating;
      final modal =
          (kind == TrackerKind.counter && onToday && !fits) ||
          (compact && !hasProgress && !fits);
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
          stacked: !hasProgress && !kind.checkable && !fits,
        ),
      );
    }

    if (cardWidth case final width?) return card(width);
    return LayoutBuilder(builder: (_, box) => card(box.maxWidth));
  }
}
