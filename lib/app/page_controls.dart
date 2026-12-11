import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'layout.dart';
import 'obsidian.dart';

typedef PageFrame = Widget Function(Widget header, Widget body);

class PageControls extends StatelessWidget {
  const PageControls({
    required this.body,
    required this.customizeLabel,
    this.leading,
    this.customize,
    this.cancel,
    this.frame,
    super.key,
  });

  final Widget body;
  final Widget? leading;
  final String customizeLabel;
  final VoidCallback? customize, cancel;
  final PageFrame? frame;

  @override
  Widget build(BuildContext context) {
    final header = Row(
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: leading,
          ),
        ),
        IconButton(
          tooltip: customizeLabel,
          icon: const Icon(Icons.tune),
          onPressed: customize,
        ),
      ],
    );
    final content =
        frame?.call(header, body) ??
        Column(
          spacing: OdinLayout.gap,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [header, body],
        );
    return PopScope(
      canPop: cancel == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) cancel?.call();
      },
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): ?cancel},
        child: Focus(autofocus: true, child: content),
      ),
    );
  }
}

class CustomizeActions extends StatelessWidget {
  const CustomizeActions(
    this.title, {
    this.options = const [],
    this.cancel,
    this.done,
    super.key,
  });

  final String title;
  final List<Widget> options;
  final VoidCallback? cancel, done;

  @override
  Widget build(BuildContext context) => Panel(
    title,
    Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ...options,
        TextButton(onPressed: cancel, child: const Text('Cancel')),
        FilledButton(onPressed: done, child: const Text('Done')),
      ],
    ),
  );
}

class ArchiveSwitch extends StatelessWidget {
  const ArchiveSwitch(this.archived, {this.toggle, super.key});

  final bool archived;
  final VoidCallback? toggle;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: surface,
      border: Border.all(color: border),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: TextButton(
          onPressed: toggle,
          child: Text(archived ? 'Show active' : 'Show archived'),
        ),
      ),
    ),
  );
}

class AddPageItem extends StatelessWidget {
  const AddPageItem(this.label, this.add, {super.key});

  final String label;
  final VoidCallback? add;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: add,
    style: OutlinedButton.styleFrom(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    icon: const Icon(Icons.add),
    label: Text(label),
  );
}
