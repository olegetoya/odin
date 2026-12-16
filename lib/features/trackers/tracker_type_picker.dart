import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import 'tracker.dart';

const _types = {
  TrackerKind.daily: (Icons.check_circle_outline, 'Daily completion'),
  TrackerKind.weekly: (
    Icons.event_available_outlined,
    'Weekly completion target',
  ),
  TrackerKind.counter: (Icons.format_list_numbered, 'Count occurrences'),
  TrackerKind.numeric: (Icons.tag, 'Record a number'),
  TrackerKind.rating: (Icons.star_border, 'Rate from 1 to 10'),
  TrackerKind.duration: (Icons.timer_outlined, 'Track elapsed time'),
  TrackerKind.time: (Icons.access_time, 'Record time of day'),
  TrackerKind.limit: (Icons.vertical_align_bottom, 'Do not exceed N'),
  TrackerKind.minimum: (Icons.vertical_align_top, 'Reach at least N'),
};

IconData trackerTypeIcon(TrackerKind kind) => _types[kind]!.$1;

Future<TrackerKind?> chooseTrackerType(BuildContext context, TrackerKind kind) {
  final palette = context.odin;
  if (OdinLayout.windows) {
    return showDialog<TrackerKind>(
      context: context,
      builder: (_) => Dialog(
        insetPadding: odinEditorInsets,
        backgroundColor: palette.surface,
        shape: odinEditorShape.copyWith(
          side: BorderSide(color: palette.border),
        ),
        child: SizedBox(width: 344, child: _TrackerTypePicker(kind)),
      ),
    );
  }
  return showModalBottomSheet<TrackerKind>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 420),
    backgroundColor: palette.surface,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
      side: BorderSide(color: palette.border),
    ),
    builder: (_) => SafeArea(top: false, child: _TrackerTypePicker(kind)),
  );
}

class _TrackerTypePicker extends StatefulWidget {
  const _TrackerTypePicker(this.current);

  final TrackerKind current;

  @override
  State<_TrackerTypePicker> createState() => _TrackerTypePickerState();
}

class _TrackerTypePickerState extends State<_TrackerTypePicker> {
  final selectedRow = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (selectedRow.currentContext case final row?) {
        Scrollable.ensureVisible(
          row,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.odin;
    final accent = theme.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Tracker type',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Close tracker type picker',
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close, size: 20, color: palette.secondary),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              primary: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final MapEntry(key: kind, value: (icon, detail))
                      in _types.entries) ...[
                    if (kind == TrackerKind.counter ||
                        kind == TrackerKind.duration ||
                        kind == TrackerKind.limit)
                      Divider(
                        height: 13,
                        indent: 8,
                        endIndent: 8,
                        color: palette.border,
                      ),
                    ListTile(
                      key: kind == widget.current ? selectedRow : null,
                      selected: kind == widget.current,
                      autofocus: OdinLayout.windows && kind == widget.current,
                      selectedTileColor: accent.withValues(alpha: .12),
                      selectedColor: palette.text,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                      ),
                      minTileHeight: 48,
                      minVerticalPadding: 5,
                      minLeadingWidth: 22,
                      horizontalTitleGap: 10,
                      leading: Icon(
                        icon,
                        size: 21,
                        color: kind == widget.current
                            ? accent
                            : palette.secondary,
                      ),
                      title: Text(
                        kind.label,
                        style: theme.textTheme.titleSmall,
                      ),
                      subtitle: Text(
                        detail,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.secondary,
                        ),
                      ),
                      trailing: SizedBox(
                        width: 20,
                        child: kind == widget.current
                            ? Icon(Icons.check, size: 18, color: accent)
                            : null,
                      ),
                      onTap: () => Navigator.pop(context, kind),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
