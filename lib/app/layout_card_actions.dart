import 'package:material_ui/material_ui.dart';

Widget layoutRemove(
  String label,
  VoidCallback? press, {
  IconData icon = Icons.remove_circle_outline,
}) => IconButton(
  visualDensity: VisualDensity.compact,
  constraints: const BoxConstraints.tightFor(width: 32, height: 36),
  padding: EdgeInsets.zero,
  tooltip: label,
  onPressed: press,
  icon: Icon(icon, size: 18),
);

enum LayoutEntityAction { archive, delete }

Widget layoutManagement(ValueChanged<LayoutEntityAction> action) => SizedBox(
  width: 38,
  height: 48,
  child: PopupMenuButton<LayoutEntityAction>(
    tooltip: 'Archive or delete',
    padding: EdgeInsets.zero,
    iconSize: 18,
    icon: const Icon(Icons.remove_circle_outline),
    onSelected: action,
    itemBuilder: (context) => [
      const PopupMenuItem(
        value: LayoutEntityAction.archive,
        child: Text('Archive'),
      ),
      PopupMenuItem(
        value: LayoutEntityAction.delete,
        child: Text(
          'Delete',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
    ],
  ),
);
