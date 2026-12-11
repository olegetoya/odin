import 'package:material_ui/material_ui.dart';

class ListOrderActions extends StatelessWidget {
  const ListOrderActions({
    required this.title,
    required this.index,
    required this.length,
    required this.onMove,
    super.key,
  });
  final String title;
  final int index, length;
  final ValueChanged<int>? onMove;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'Move $title earlier',
        onPressed: index == 0 || onMove == null
            ? null
            : () => onMove!(index - 1),
        icon: const Icon(Icons.arrow_upward, size: 18),
      ),
      IconButton(
        tooltip: 'Move $title later',
        onPressed: index + 1 == length || onMove == null
            ? null
            : () => onMove!(index + 1),
        icon: const Icon(Icons.arrow_downward, size: 18),
      ),
      _ReorderHandle(index, enabled: length > 1 && onMove != null),
    ],
  );
}

class _ReorderHandle extends StatelessWidget {
  const _ReorderHandle(this.index, {required this.enabled});
  final int index;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final handle = SizedBox(
      width: 32,
      height: 48,
      child: ColoredBox(
        color: Colors.transparent,
        child: Center(
          child: CustomPaint(
            size: const Size.square(18),
            painter: _GripVertical(
              enabled
                  ? IconTheme.of(context).color ?? theme.colorScheme.onSurface
                  : theme.disabledColor,
            ),
          ),
        ),
      ),
    );
    if (!enabled) return handle;
    final mobile = switch (theme.platform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };
    return Tooltip(
      message: mobile ? 'Hold and drag to reorder' : 'Drag to reorder',
      child: mobile
          ? ReorderableDelayedDragStartListener(index: index, child: handle)
          : ReorderableDragStartListener(index: index, child: handle),
    );
  }
}

class _GripVertical extends CustomPainter {
  const _GripVertical(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / 24;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * unit;
    for (final x in [9, 15]) {
      for (final y in [5, 12, 19]) {
        canvas.drawCircle(Offset(x * unit, y * unit), unit, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_GripVertical previous) => color != previous.color;
}
