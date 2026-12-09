import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/completion_checkbox.dart';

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
  String hex = '';
  bool invalid = false;
  @override
  Widget build(BuildContext context) => Panel(
    'Appearance',
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Accent color'),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in accents.entries)
              ChoiceChip(
                selected: widget.accent == item.value,
                avatar: CircleAvatar(backgroundColor: Color(item.value)),
                label: Text(item.key),
                onSelected: (_) => widget.change('accent', item.value),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          onChanged: (value) => hex = value,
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
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Comfortable spacing'),
          value: widget.comfortable,
          onChanged: (value) => widget.change('comfortable', value ? 1 : 0),
        ),
        const Text('Checkbox style'),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            final accent = Theme.of(context).colorScheme.primary;
            final columns = box.maxWidth >= 430 ? 4 : 2;
            const gap = 8.0;
            final width = (box.maxWidth - (columns - 1) * gap) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final style in CompletionStyle.values)
                  SizedBox(
                    width: width,
                    child: ChoiceChip(
                      selected: widget.completionStyle == style,
                      showCheckmark: false,
                      selectedColor: accent.withValues(alpha: .14),
                      side: BorderSide(
                        color: widget.completionStyle == style
                            ? accent
                            : border,
                      ),
                      labelStyle: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                      onSelected: (_) =>
                          widget.change(completionStylePreference, style.index),
                      label: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExcludeSemantics(
                            child: IgnorePointer(
                              child: ExcludeFocus(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (final value in [true, false])
                                        CompletionCheckbox(
                                          value: value,
                                          preview: style,
                                          onChanged: (_) {},
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Text(style.label),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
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
    ),
  );
  void apply() {
    final value = hex.trim().replaceFirst(RegExp('^#'), '');
    final valid = RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(value);
    setState(() => invalid = !valid);
    if (valid) {
      widget.change('accent', 0xff000000 | int.parse(value, radix: 16));
    }
  }
}
