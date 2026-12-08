import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';

class Appearance extends StatefulWidget {
  const Appearance(this.accent, this.comfortable, this.change, {super.key});
  final int accent;
  final bool comfortable;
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
        TextButton(
          onPressed: () async {
            await widget.change('accent', accents['Emerald']!);
            await widget.change('comfortable', 0);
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
