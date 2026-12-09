import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';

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
        const Divider(height: 1, color: border),
        ...widget.rows,
        if (widget.more.isNotEmpty) ...[
          if (expanded) ...widget.more,
          const Divider(height: 1, color: border),
          Semantics(
            expanded: expanded,
            child: TextButton(
              onPressed: () => setState(() => expanded = !expanded),
              style: TextButton.styleFrom(foregroundColor: secondary),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                children: [
                  Text(expanded ? 'Show less' : 'More settings'),
                  Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                  ),
                ],
              ),
            ),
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
    super.key,
  });

  final String label;
  final String? help;
  final Widget control;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      style: TextStyle(color: enabled ? null : secondary),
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
                style: const TextStyle(color: secondary, fontSize: 12),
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
      style: onChanged == null ? const TextStyle(color: secondary) : null,
    ),
    subtitle: help == null
        ? null
        : Text(help!, style: const TextStyle(color: secondary)),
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
        color: raised,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: border),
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
