import 'package:material_ui/material_ui.dart';

class ReorderHandle extends StatelessWidget {
  const ReorderHandle(this.index, {super.key});
  final int index;

  @override
  Widget build(BuildContext context) {
    const handle = SizedBox(
      width: 32,
      height: 48,
      child: Icon(Icons.drag_handle),
    );
    final mobile = switch (Theme.of(context).platform) {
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
