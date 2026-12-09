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
    this.stacked = false,
    this.onTrackersPage = false,
    super.key,
  });

  final Tracker tracker;
  final Widget? control, actions, detail;
  final bool stacked;
  final bool onTrackersPage;
  static const maxDesktopWidth = 530.0;
  static const minTrackersPageHeight = 86.0;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 6),
    constraints: onTrackersPage
        ? const BoxConstraints(minHeight: minTrackersPageHeight)
        : null,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: surface,
      border: Border.all(color: border),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            spacing: 6,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary
                      .withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(6),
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
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        tracker.kind.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: secondary, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
              if (!stacked) ?control,
              ?actions,
            ],
          ),
          if (stacked && control != null)
            Align(alignment: AlignmentDirectional.centerStart, child: control),
          if (detail != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 25),
              child: detail!,
            ),
        ],
      ),
    ),
  );
}
