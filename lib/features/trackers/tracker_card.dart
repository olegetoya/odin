import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import 'tracker.dart';
import 'tracker_icon_picker.dart';

class TrackerCard extends StatelessWidget {
  const TrackerCard({
    required this.tracker,
    this.control,
    this.actions,
    this.detail,
    this.progress,
    this.stacked = false,
    this.actionsBelow = false,
    this.onTrackersPage = false,
    super.key,
  });

  final Tracker tracker;
  final Widget? control, actions, detail, progress;
  final bool stacked, actionsBelow;
  final bool onTrackersPage;
  static const horizontalInsets = 22.0;
  static const iconWidth = 32.0;
  static const rowGap = 6.0;
  static const minTrackersPageHeight = 86.0;

  bool get _hasTimeControl =>
      tracker.kind == TrackerKind.time || tracker.kind == TrackerKind.duration;

  String? get _subtitle => switch (tracker.kind) {
    TrackerKind.daily => 'Daily',
    TrackerKind.weekly => 'Weekly',
    TrackerKind.numeric when onTrackersPage => 'Measurement',
    TrackerKind.counter when onTrackersPage => 'Count',
    TrackerKind.time || TrackerKind.duration => tracker.kind.label,
    _ when onTrackersPage => tracker.kind.label,
    _ => null,
  };

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 6),
    constraints: onTrackersPage
        ? const BoxConstraints(minHeight: minTrackersPageHeight)
        : null,
    padding: EdgeInsets.symmetric(
      horizontal: _hasTimeControl ? 8 : 10,
      vertical: 6,
    ),
    decoration: BoxDecoration(
      color: context.odin.surface,
      border: Border.all(color: context.odin.border),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            spacing: _hasTimeControl ? 4 : rowGap,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary
                      .withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Padding(
                  padding: EdgeInsets.all(_hasTimeControl ? 4 : 6),
                  child: TrackerGlyph(
                    tracker.icon,
                    key: ValueKey(tracker.icon),
                  ),
                ),
              ),
              Expanded(
                child: Tooltip(
                  message: tracker.title,
                  excludeFromSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tracker.title,
                        maxLines:
                            tracker.kind == TrackerKind.counter ||
                                tracker.kind == TrackerKind.limit ||
                                tracker.kind == TrackerKind.time ||
                                tracker.kind == TrackerKind.duration
                            ? 1
                            : 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (_subtitle case final subtitle?)
                        _hasTimeControl
                            ? FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  subtitle,
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: context.odin.secondary,
                                    fontSize: 11,
                                  ),
                                ),
                              )
                            : Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.odin.secondary,
                                  fontSize: 11,
                                ),
                              ),
                    ],
                  ),
                ),
              ),
              if (!stacked) ?control,
              if (!actionsBelow) ?actions,
            ],
          ),
          if (stacked && control != null)
            Align(alignment: AlignmentDirectional.centerStart, child: control),
          if (actionsBelow && actions != null)
            Align(alignment: AlignmentDirectional.centerEnd, child: actions),
          if (detail != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 25),
              child: detail!,
            ),
          if (progress != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: onTrackersPage
                  ? Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 508),
                        child: progress,
                      ),
                    )
                  : progress,
            ),
        ],
      ),
    ),
  );
}
