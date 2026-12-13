import 'dart:async';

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
              onPressed: () => Navigator.pop(context, (start: start, end: end)),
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
    this.advanceMonth,
    super.key,
  });

  final Map<DateTime, GlobalKey> cells;
  final void Function(DateTime start, DateTime end, bool pending) select;
  final Widget child;
  final bool haptics;
  final void Function(bool cancelled)? finish;
  final DateTime? Function(int direction)? advanceMonth;

  @override
  State<RangeGestureRegion> createState() => _RangeGestureRegionState();
}

class _RangeGestureRegionState extends State<RangeGestureRegion> {
  DateTime? start, last;
  Timer? _dwell;
  Offset? _pointer;
  int _direction = 0;

  @override
  void dispose() {
    _dwell?.cancel();
    super.dispose();
  }

  int _edge(Offset position) {
    if (widget.advanceMonth == null) return 0;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return 0;
    final point = box.globalToLocal(position);
    if (point.dy < 0 || point.dy >= box.size.height) return 0;
    final edge = (box.size.width * .07).clamp(14.0, 24.0);
    if (point.dx <= edge && point.dx >= -edge) return -1;
    if (point.dx >= box.size.width - edge &&
        point.dx <= box.size.width + edge) {
      return 1;
    }
    return 0;
  }

  void _watchEdge(Offset position) {
    _pointer = position;
    final direction = _edge(position);
    if (direction == _direction) return;
    _dwell?.cancel();
    _direction = direction;
    if (direction == 0) return;
    _dwell = Timer.periodic(const Duration(milliseconds: 500), (timer) {
      final first = start;
      if (first == null || ModalRoute.of(context)?.isCurrent == false) {
        clear(cancelled: true);
        return;
      }
      final boundary = widget.advanceMonth?.call(direction);
      if (boundary == null) {
        timer.cancel();
        return;
      }
      last = boundary;
      widget.select(first, boundary, false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || start != first || _direction != direction) return;
        final point = _pointer;
        if (point != null) _selectAt(point);
      });
    });
  }

  void _begin(Offset position, {required bool pending}) {
    final first = dayAt(position);
    if (first == null) return;
    start = last = first;
    if (pending) {
      if (widget.haptics) HapticFeedback.selectionClick();
      widget.select(first, first, true);
    }
    _watchEdge(position);
  }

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
    if (start == null) return;
    _watchEdge(position);
    _selectAt(position);
  }

  void _selectAt(Offset position) {
    final first = start;
    final end = dayAt(position);
    if (first != null && end != null && last != end) {
      last = end;
      widget.select(first, end, false);
    }
  }

  void clear({bool cancelled = false}) {
    if (start == null) return;
    _dwell?.cancel();
    _pointer = null;
    _direction = 0;
    start = last = null;
    widget.finish?.call(cancelled);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    supportedDevices: const {PointerDeviceKind.mouse},
    dragStartBehavior: DragStartBehavior.down,
    onPanStart: (details) => _begin(details.globalPosition, pending: false),
    onPanUpdate: (details) => update(details.globalPosition),
    onPanEnd: (_) => clear(),
    onPanCancel: () => clear(cancelled: true),
    child: GestureDetector(
      supportedDevices: const {
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
      },
      onLongPressStart: (details) =>
          _begin(details.globalPosition, pending: true),
      onLongPressMoveUpdate: (details) => update(details.globalPosition),
      onLongPressEnd: (_) => clear(),
      onLongPressCancel: () => clear(cancelled: true),
      child: widget.child,
    ),
  );
}
