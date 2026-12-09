import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/completion_checkbox.dart';
import 'settings_section.dart';

class Appearance extends StatefulWidget {
  const Appearance(
    this.accent,
    this.comfortable,
    this.completionStyle,
    this.change, {
    super.key,
  });
  final int accent;
  final bool comfortable;
  final CompletionStyle completionStyle;
  final Future<void> Function(String, int) change;
  @override
  State<Appearance> createState() => _AppearanceState();
}

class _AppearanceState extends State<Appearance> {
  bool invalid = false;
  @override
  Widget build(BuildContext context) => SettingsSection(
    'Appearance',
    [
      LayoutBuilder(
        builder: (context, box) => SettingRow(
          'Accent color',
          box.maxWidth >= 700
              ? Wrap(
                  children: [
                    for (final entry in accents.entries)
                      IconButton(
                        tooltip: entry.key,
                        isSelected: widget.accent == entry.value,
                        onPressed: () => widget.change('accent', entry.value),
                        icon: CircleAvatar(
                          radius: 8,
                          backgroundColor: Color(entry.value),
                        ),
                        selectedIcon: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Color(entry.value)),
                          ),
                          child: CircleAvatar(
                            radius: 8,
                            backgroundColor: Color(entry.value),
                          ),
                        ),
                      ),
                  ],
                )
              : TextButton.icon(
                  onPressed: pickAccent,
                  icon: CircleAvatar(
                    radius: 8,
                    backgroundColor: Color(widget.accent),
                  ),
                  label: Text(
                    accents.entries
                            .where((entry) => entry.value == widget.accent)
                            .firstOrNull
                            ?.key ??
                        'Custom',
                  ),
                ),
        ),
      ),
      SettingRow(
        'Checkbox style',
        TextButton(
          key: const ValueKey('Checkbox style picker'),
          onPressed: pickCheckbox,
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              preview(widget.completionStyle, [true]),
              Text(widget.completionStyle.label),
              const Icon(Icons.expand_more, size: 18),
            ],
          ),
        ),
      ),
    ],
    more: [
      const SizedBox(height: 10),
      TextField(
        controller: hexController,
        decoration: InputDecoration(
          labelText: 'Custom HEX',
          hintText: '#3FB950',
          errorText: invalid ? 'Enter six hexadecimal digits' : null,
          suffixIcon: IconButton(
            tooltip: 'Apply color',
            onPressed: apply,
            icon: const Icon(Icons.check),
          ),
        ),
        onSubmitted: (_) => apply(),
      ),
      SettingSwitch(
        'Comfortable spacing',
        widget.comfortable,
        (value) => widget.change('comfortable', value ? 1 : 0),
      ),
      TextButton(
        onPressed: () async {
          await widget.change('accent', accents['Emerald']!);
          await widget.change('comfortable', 0);
          await widget.change(
            completionStylePreference,
            CompletionStyle.classic.index,
          );
        },
        child: const Text('Reset appearance'),
      ),
    ],
  );

  final hexController = TextEditingController();

  @override
  void dispose() {
    hexController.dispose();
    super.dispose();
  }

  Future<void> pickAccent() async {
    final choice = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Accent color'),
        scrollable: true,
        content: SizedBox(
          width: 360,
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final entry in accents.entries)
                ChoiceChip(
                  avatar: CircleAvatar(backgroundColor: Color(entry.value)),
                  label: Text(entry.key),
                  selected: widget.accent == entry.value,
                  onSelected: (_) => Navigator.pop(context, entry.value),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice != null && mounted) await widget.change('accent', choice);
  }

  Future<void> pickCheckbox() async {
    final choice = await showDialog<CompletionStyle>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Checkbox style'),
        scrollable: true,
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final style in CompletionStyle.values)
                Semantics(
                  selected: widget.completionStyle == style,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    selected: widget.completionStyle == style,
                    title: Text(style.label),
                    trailing: preview(style, [true, false]),
                    onTap: () => Navigator.pop(context, style),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice != null && mounted) {
      await widget.change(completionStylePreference, choice.index);
    }
  }

  Widget preview(CompletionStyle style, List<bool> values) => ExcludeSemantics(
    child: ExcludeFocus(
      child: IgnorePointer(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final value in values)
              CompletionCheckbox(
                value: value,
                preview: style,
                onChanged: (_) {},
              ),
          ],
        ),
      ),
    ),
  );

  void apply() {
    final value = hexController.text.trim().replaceFirst(RegExp('^#'), '');
    final valid = RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(value);
    setState(() => invalid = !valid);
    if (valid) {
      widget.change('accent', 0xff000000 | int.parse(value, radix: 16));
    }
  }
}
