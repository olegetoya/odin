import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/completion_checkbox.dart';

import '../../app/obsidian.dart';
import '../../app/undo.dart';
import 'habit_progress.dart';
import 'streak_display.dart';
import 'tracker.dart';
import 'tracker_card.dart';
import 'tracker_repository.dart';

class HabitLine extends StatefulWidget {
  const HabitLine({
    required this.tracker,
    required this.day,
    required this.today,
    required this.data,
    this.repository,
    this.compact = false,
    this.management,
    this.onTrackersPage = false,
    super.key,
  });

  final Tracker tracker;
  final DateTime day;
  final DateTime today;
  final TrackerSnapshot data;
  final TrackerRepository? repository;
  final bool compact;
  final bool onTrackersPage;
  final Widget? management;

  @override
  State<HabitLine> createState() => _HabitLineState();
}

class _HabitLineState extends State<HabitLine> {
  int pulse = 0;

  @override
  Widget build(BuildContext context) {
    final HabitLine(
      :tracker,
      :day,
      :today,
      :data,
      :repository,
      :compact,
      :management,
    ) = widget;
    final weekly = tracker.kind == TrackerKind.weekly;
    final progress = !day.isBefore(tracker.start)
        ? HabitProgress.calculate(
            tracker,
            data,
            day.isAfter(today) ? today : day,
          )
        : null;
    final streak = progress == null
        ? null
        : StreakDisplay(progress: progress, weekly: weekly, pulse: pulse);
    final meter = weekly && progress != null && progress.weekTarget > 0
        ? Column(
            spacing: 4,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${progress.weekCount} / ${progress.weekTarget}${progress.weekFrozen ? ' · Frozen' : ''}',
                style: TextStyle(fontSize: 11, color: context.odin.secondary),
                maxLines: compact ? 1 : null,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: LinearProgressIndicator(
                  value: (progress.weekCount / progress.weekTarget)
                      .clamp(0, 1)
                      .toDouble(),
                  minHeight: progressThickness,
                ),
              ),
            ],
          )
        : null;
    final checkbox = habitCheckbox(
      context,
      tracker,
      day,
      today,
      data,
      repository,
      completed: _completedToday,
    );
    return TrackerCard(
      tracker: tracker,
      onTrackersPage: widget.onTrackersPage,
      control: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (repository == null)
            ExcludeFocus(child: IgnorePointer(child: checkbox))
          else
            checkbox,
          ?streak,
        ],
      ),
      actions: management,
      detail: progress == null
          ? Text(
              'Starts ${MaterialLocalizations.of(context).formatMediumDate(tracker.start)}',
              style: TextStyle(color: context.odin.secondary),
            )
          : compact
          ? null
          : Text(
              'Best: ${progress.best} ${weekly ? 'weeks' : 'days'} · Total: ${progress.total}',
              style: TextStyle(color: context.odin.secondary, fontSize: 12),
            ),
      progress: meter,
    );
  }

  void _completedToday() {
    if (!mounted || widget.day != widget.today) return;
    setState(() => pulse++);
    if (HabitPresentation.of(context)?.haptics != false &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      HapticFeedback.selectionClick();
    }
  }
}

CompletionCheckbox habitCheckbox(
  BuildContext context,
  Tracker tracker,
  DateTime day,
  DateTime today,
  TrackerSnapshot data,
  TrackerRepository? repository, {
  VoidCallback? completed,
  String? semanticLabel,
}) => CompletionCheckbox(
  semanticLabel: semanticLabel ?? 'Complete ${tracker.title}',
  value: data.value(tracker, day) == true,
  onChanged: !tracker.covers(day) || day.isAfter(today)
      ? null
      : repository == null
      ? (_) {}
      : (_) => runChange(
          context,
          () => repository.toggleHabit(tracker.id, day, completed ?? () {}),
        ),
);
