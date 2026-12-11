import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'layout.dart';
import 'obsidian.dart';
import 'sticky_disclosure.dart';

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
        IconButton(
          tooltip: customizeLabel,
          icon: const Icon(Icons.tune),
          onPressed: customize,
        ),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: leading,
          ),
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
        CustomizeButton('Cancel', cancel),
        FilledButton(
          style: _customizeStyle,
          onPressed: done,
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

final _customizeStyle = ButtonStyle(
  minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
  shape: WidgetStatePropertyAll(
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
  ),
  visualDensity: VisualDensity.standard,
);

class CustomizeButton extends StatelessWidget {
  const CustomizeButton(this.label, this.onPressed, {super.key});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton(
      style: _customizeStyle.copyWith(
        side: WidgetStateProperty.resolveWith(
          (states) => BorderSide(
            color: scheme.primary.withValues(
              alpha: states.contains(WidgetState.disabled) ? .24 : .75,
            ),
          ),
        ),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}

class AddStandardPanel extends StatelessWidget {
  const AddStandardPanel(this.tooltip, this.onPressed, {super.key});
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: CustomizeButton('Add standard panel', onPressed),
  );
}

class StandardPanelMenu<T> extends StatelessWidget {
  const StandardPanelMenu({
    required this.tooltip,
    required this.items,
    required this.onSelected,
    this.enabled = true,
    super.key,
  });
  final String tooltip;
  final List<PopupMenuEntry<T>> items;
  final ValueChanged<T> onSelected;
  final bool enabled;

  Future<void> _open(BuildContext context) async {
    final anchor = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final bottomLeft = anchor.localToGlobal(
      anchor.size.bottomLeft(Offset.zero),
      ancestor: overlay,
    );
    final selected = await showMenu<T>(
      context: context,
      position: RelativeRect.fromSize(
        bottomLeft & Size(anchor.size.width, 0),
        overlay.size,
      ),
      items: items,
    );
    if (context.mounted && selected != null) onSelected(selected);
  }

  @override
  Widget build(BuildContext context) => AddStandardPanel(
    tooltip,
    enabled && items.isNotEmpty ? () => _open(context) : null,
  );
}

class ArchiveDisclosure extends StatelessWidget {
  const ArchiveDisclosure(
    this.expanded, {
    required this.toggle,
    required this.content,
    super.key,
  });

  final bool expanded;
  final VoidCallback toggle;
  final Widget content;

  @override
  Widget build(BuildContext context) {
    Widget button(VoidCallback press) => Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: press,
        icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
        label: Text(expanded ? 'Hide archived' : 'Show archived'),
      ),
    );
    return expanded
        ? StickyDisclosure(body: content, footer: button, collapse: toggle)
        : button(toggle);
  }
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
