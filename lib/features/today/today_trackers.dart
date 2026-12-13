import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/layout.dart';
import '../../app/panel_preview.dart';
import '../trackers/tracker.dart';
import '../trackers/day_conditions.dart';
import '../trackers/tracker_repository.dart';
import '../trackers/tracker_row.dart';

class TodayTrackers extends StatefulWidget {
  const TodayTrackers(
    this.day,
    this.data,
    this.repository, {
    this.panelWidth,
    this.freezeAvailable = false,
    super.key,
  });
  final DateTime day;
  final TrackerSnapshot data;
  final TrackerRepository repository;
  final double? panelWidth;
  final bool freezeAvailable;

  @override
  State<TodayTrackers> createState() => _TodayTrackersState();
}

class _TodayTrackersState extends State<TodayTrackers> {
  static const _previewMaxWidth = 530.0;
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final TodayTrackers(:day, :data, :repository, :panelWidth) = widget;
    final cardWidth = panelWidth == null
        ? null
        : math.min(
            _previewMaxWidth,
            panelWidth - 2 * (Panel.inset + Panel.outline),
          );
    final listed = data.trackers
        .where((tracker) => tracker.archived == null && tracker.covers(day))
        .toList();
    final limit = OdinLayout.todayLimit;
    if (listed.length <= limit) expanded = false;
    return Panel(
      'Today’s trackers',
      const SizedBox.shrink(),
      minimumHeaderHeight: 48,
      buildPreview: (header) => PanelPreview(
        header: header,
        label: 'trackers',
        empty: Text('No active trackers.'),
        expanded: expanded,
        toggle: () => setState(() => expanded = !expanded),
        rows: [
          for (final tracker in listed)
            ConstrainedBox(
              key: ValueKey((tracker.id, day)),
              constraints: const BoxConstraints(maxWidth: _previewMaxWidth),
              child: TrackerRow(
                tracker: tracker,
                day: day,
                today: day,
                data: data,
                repository: repository,
                compact: !expanded,
                onToday: true,
                showHabitStats: false,
                cardWidth: cardWidth,
              ),
            ),
        ],
      ),
      trailingTitleAction: true,
      titleAction: widget.freezeAvailable
          ? StreakFreezeButton(
              data,
              repository,
              day: day,
              compact: !OdinLayout.windows,
            )
          : null,
    );
  }
}
