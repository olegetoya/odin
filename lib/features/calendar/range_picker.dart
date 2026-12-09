import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';
import '../../core/day.dart';

DateSpan orderedDays(DateTime a, DateTime b) =>
    a.isAfter(b) ? (start: b, end: a) : (start: a, end: b);

Future<DateSpan?> pickPlannerRange(BuildContext context, DateSpan initial) {
  var start = initial.start, end = initial.end;
  return showDialog<DateSpan>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final dates = MaterialLocalizations.of(context);
        Future<void> pick(bool first) async {
          final result = await pickDay(
            context,
            first ? start : end,
            first ? 'Start date' : 'End date',
          );
          if (!context.mounted || result == null) return;
          update(() {
            if (first) {
              start = result;
            } else {
              end = result;
            }
          });
        }

        return AlertDialog(
          title: const Text('Select range'),
          scrollable: true,
          content: SizedBox(
            width: 350,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Start date'),
                  subtitle: Text(dates.formatCompactDate(start)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pick(true),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('End date'),
                  subtitle: Text(dates.formatCompactDate(end)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pick(false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, orderedDays(start, end)),
              child: const Text('Apply range'),
            ),
          ],
        );
      },
    ),
  );
}

class RangeGestureRegion extends StatefulWidget {
  const RangeGestureRegion({
    required this.cells,
    required this.select,
    required this.child,
    this.haptics = false,
    this.finish,
    super.key,
  });

  final Map<DateTime, GlobalKey> cells;
  final void Function(DateTime start, DateTime end, bool pending) select;
  final Widget child;
  final bool haptics;
  final void Function(bool cancelled)? finish;

  @override
  State<RangeGestureRegion> createState() => _RangeGestureRegionState();
}

class _RangeGestureRegionState extends State<RangeGestureRegion> {
  DateTime? start, last;

  DateTime? dayAt(Offset position) {
    for (final MapEntry(key: key, value: value) in widget.cells.entries) {
      final box = value.currentContext?.findRenderObject();
      if (box is RenderBox &&
          box.hasSize &&
          (Offset.zero & box.size).contains(box.globalToLocal(position))) {
        return key;
      }
    }
    return null;
  }

  void update(Offset position) {
    final first = start;
    final end = dayAt(position);
    if (first != null && end != null && last != end) {
      last = end;
      widget.select(first, end, false);
    }
  }

  void clear({bool cancelled = false}) {
    start = last = null;
    widget.finish?.call(cancelled);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    supportedDevices: const {PointerDeviceKind.mouse},
    dragStartBehavior: DragStartBehavior.down,
    onPanStart: (details) => start = last = dayAt(details.globalPosition),
    onPanUpdate: (details) => update(details.globalPosition),
    onPanEnd: (_) => clear(),
    onPanCancel: () => clear(cancelled: true),
    child: GestureDetector(
      supportedDevices: const {
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
      },
      onLongPressStart: (details) {
        final first = dayAt(details.globalPosition);
        if (first == null) return;
        start = last = first;
        if (widget.haptics) HapticFeedback.selectionClick();
        widget.select(first, first, true);
      },
      onLongPressMoveUpdate: (details) => update(details.globalPosition),
      onLongPressEnd: (_) => clear(),
      onLongPressCancel: () => clear(cancelled: true),
      child: widget.child,
    ),
  );
}
