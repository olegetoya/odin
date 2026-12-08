import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/undo.dart';
import 'habit_progress.dart';
import 'streak_display.dart';
import 'tracker.dart';
import 'tracker_repository.dart';

class HabitLine extends StatefulWidget {
  const HabitLine({
    required this.tracker,
    required this.day,
    required this.today,
    required this.data,
    required this.repository,
    this.compact = false,
    this.management,
    super.key,
  });

  final Tracker tracker;
  final DateTime day;
  final DateTime today;
  final TrackerSnapshot data;
  final TrackerRepository repository;
  final bool compact;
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
    final checked = data.value(tracker, day) == true;
    final weekly = tracker.kind == TrackerKind.weekly;
    final editable = tracker.covers(day) && !day.isAfter(today);
    final progress = !day.isBefore(tracker.start)
        ? HabitProgress.calculate(
            tracker,
            data,
            day.isAfter(today) ? today : day,
          )
        : null;
    final streak = progress == null
        ? null
        : StreakDisplay(
            progress: progress,
            weekly: weekly,
            compact: compact,
            pulse: pulse,
          );
    final meter = weekly && progress != null && progress.weekTarget > 0
        ? Column(
            spacing: 4,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${progress.weekCount} / ${progress.weekTarget}${progress.weekFrozen ? ' · Frozen' : ''}',
                style: const TextStyle(fontSize: 11, color: secondary),
                maxLines: compact ? 1 : null,
              ),
              LinearProgressIndicator(
                value: (progress.weekCount / progress.weekTarget)
                    .clamp(0, 1)
                    .toDouble(),
                minHeight: 4,
              ),
            ],
          )
        : null;
    final heading = Text(
      tracker.title,
      style: const TextStyle(fontWeight: FontWeight.w600),
      maxLines: compact ? 1 : null,
      overflow: compact ? TextOverflow.ellipsis : null,
    );
    final checkbox = Checkbox(
      semanticLabel: 'Complete ${tracker.title}',
      value: checked,
      onChanged: editable
          ? (_) => runUndoableChange(
              context,
              'Entry updated',
              () => repository.toggleHabit(tracker.id, day, _completedToday),
              repository.undo,
            )
          : null,
    );
    if (compact) {
      return SizedBox(
        height: 52,
        child: Row(
          spacing: 6,
          children: [
            checkbox,
            Expanded(
              child: Column(
                spacing: 2,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [heading, ?meter],
              ),
            ),
            if (streak != null) Flexible(child: streak),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              checkbox,
              Expanded(child: heading),
              ?management,
            ],
          ),
          if (progress == null)
            Text(
              'Starts ${MaterialLocalizations.of(context).formatMediumDate(tracker.start)}',
              style: const TextStyle(color: secondary),
            ),
          if (streak != null || meter != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 44, bottom: 4),
              child: Column(
                spacing: 4,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [?streak, ?meter],
              ),
            ),
        ],
      ),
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
