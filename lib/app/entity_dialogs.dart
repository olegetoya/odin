import 'package:material_ui/material_ui.dart';

import 'obsidian.dart';

Future<T?> chooseDialogOption<T>(
  BuildContext context, {
  required String title,
  required List<({T value, String label, String? detail, IconData? icon})>
  options,
}) => showDialog<T>(
  context: context,
  builder: (context) => AlertDialog(
    shape: odinEditorShape,
    insetPadding: odinEditorInsets,
    scrollable: true,
    title: Text(title),
    content: SizedBox(
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, option) in options.indexed) ...[
            if (index != 0) const Divider(height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              minVerticalPadding: 12,
              leading: option.icon == null ? null : Icon(option.icon),
              title: Text(
                option.label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: option.detail == null
                  ? null
                  : Text(
                      option.detail!,
                      style: TextStyle(color: context.odin.secondary),
                    ),
              onTap: () => Navigator.pop(context, option.value),
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
    ],
  ),
);

Future<bool?> choosePinnedCardFate(
  BuildContext context, {
  required String entity,
  required String action,
}) => showDialog<bool>(
  context: context,
  builder: (_) => _PinFateDialog(entity, action),
);

class _PinFateDialog extends StatefulWidget {
  const _PinFateDialog(this.entity, this.action);

  final String entity, action;

  @override
  State<_PinFateDialog> createState() => _PinFateDialogState();
}

class _PinFateDialogState extends State<_PinFateDialog> {
  bool keep = true;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.action} ${widget.entity}?'),
    scrollable: true,
    content: RadioGroup<bool>(
      groupValue: keep,
      onChanged: (value) => setState(() => keep = value ?? true),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('This ${widget.entity} is also pinned to Today.'),
          const RadioListTile(value: true, title: Text('Keep on Today')),
          const RadioListTile(
            value: false,
            title: Text('Remove from Today as well'),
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
        onPressed: () => Navigator.pop(context, keep),
        child: Text(widget.action),
      ),
    ],
  );
}

Future<bool> confirmEntityDeletion(
  BuildContext context, {
  required String entity,
  required bool permanent,
  String? consequences,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          permanent ? 'Delete $entity permanently?' : 'Delete $entity?',
        ),
        scrollable: true,
        content: Text(
          [?consequences, 'This action cannot be undone.'].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(permanent ? 'Delete permanently' : 'Delete'),
          ),
        ],
      ),
    ) ??
    false;
