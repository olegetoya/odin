import 'package:material_ui/material_ui.dart';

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
