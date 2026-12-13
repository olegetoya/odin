import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../app/sticky_disclosure.dart';

class SettingsSection extends StatefulWidget {
  const SettingsSection(
    this.title,
    this.rows, {
    this.more = const [],
    super.key,
  });

  final String title;
  final List<Widget> rows, more;

  @override
  State<SettingsSection> createState() => _SettingsSectionState();
}

class _SettingsSectionState extends State<SettingsSection> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) => Panel(
    widget.title,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: 1, color: context.odin.border),
        ...widget.rows,
        if (widget.more.isNotEmpty) ...[
          if (expanded) ...widget.more,
          Divider(height: 1, color: context.odin.border),
          DisclosureButton(
            expanded ? 'Show less' : 'More settings',
            expanded,
            () => setState(() => expanded = !expanded),
          ),
        ],
      ],
    ),
    headerGap: 10,
  );
}

class SettingRow extends StatelessWidget {
  const SettingRow(
    this.label,
    this.control, {
    this.help,
    this.enabled = true,
    this.controlFlex = 1,
    super.key,
  });

  final String label;
  final String? help;
  final Widget control;
  final bool enabled;
  final int controlFlex;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      style: TextStyle(color: enabled ? null : context.odin.secondary),
    );
    return Semantics(
      enabled: enabled,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, box) {
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                if (box.maxWidth < 260 * scale) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      text,
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: control,
                      ),
                    ],
                  );
                }
                return Row(
                  spacing: 8,
                  children: [
                    Expanded(child: text),
                    Expanded(
                      flex: controlFlex,
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: control,
                      ),
                    ),
                  ],
                );
              },
            ),
            if (help != null)
              Text(
                help!,
                style: TextStyle(color: context.odin.secondary, fontSize: 12),
              ),
          ],
        ),
      ),
    );
  }
}

class SettingSwitch extends StatelessWidget {
  const SettingSwitch(
    this.label,
    this.value,
    this.onChanged, {
    this.help,
    super.key,
  });

  final String label;
  final String? help;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    minTileHeight: OdinLayout.windows ? null : 48,
    title: Text(
      label,
      style: onChanged == null
          ? TextStyle(color: context.odin.secondary)
          : null,
    ),
    subtitle: help == null
        ? null
        : Text(help!, style: TextStyle(color: context.odin.secondary)),
    value: onChanged != null && value,
    onChanged: onChanged,
  );
}

class SettingChoice<T> extends StatelessWidget {
  const SettingChoice(this.value, this.items, this.onChanged, {super.key});

  final T value;
  final Map<T, String> items;
  final ValueChanged<T?>? onChanged;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 200),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.odin.raised,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: context.odin.border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            isExpanded: true,
            onChanged: onChanged,
            items: [
              for (final item in items.entries)
                DropdownMenuItem(value: item.key, child: Text(item.value)),
            ],
          ),
        ),
      ),
    ),
  );
}
