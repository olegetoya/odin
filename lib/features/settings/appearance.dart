import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/completion_checkbox.dart';
import '../../app/interface_scale.dart';
import '../../app/layout.dart';
import 'settings_section.dart';
import 'custom_accent_dialog.dart';

class Appearance extends StatefulWidget {
  const Appearance(
    this.appearance,
    this.comfortable,
    this.completionStyle,
    this.change, {
    required this.interfaceScale,
    super.key,
  });
  final OdinAppearance appearance;
  final bool comfortable;
  final CompletionStyle completionStyle;
  final int interfaceScale;
  final Future<void> Function(String, int) change;
  @override
  State<Appearance> createState() => _AppearanceState();
}

class _AppearanceState extends State<Appearance> {
  Future<void> applyAppearance(OdinAppearance appearance) =>
      widget.change(appearancePreference, appearance.encoded);

  Future<void> pickCustom() async {
    final choice = await showDialog<OdinAppearance>(
      context: context,
      builder: (context) => CustomAccentDialog(widget.appearance),
    );
    if (choice != null && mounted) await applyAppearance(choice);
  }

  Widget section(String label, Widget child) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      Text(label, style: Theme.of(context).textTheme.titleSmall),
      child,
    ],
  );

  Widget tile({
    required String label,
    required Widget preview,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final palette = context.odin;
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.text,
          backgroundColor: selected ? palette.raised : palette.surface,
          side: BorderSide(
            color: selected ? palette.secondary : palette.border,
          ),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        ),
        child: Stack(
          children: [
            Center(
              child: Column(
                spacing: 4,
                mainAxisSize: MainAxisSize.min,
                children: [
                  preview,
                  Text(label, textAlign: TextAlign.center),
                ],
              ),
            ),
            if (selected)
              const PositionedDirectional(
                top: 0,
                end: 0,
                child: Icon(Icons.check, size: 14),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SettingsSection(
    'Appearance',
    [
      section(
        'Theme',
        Row(
          children: [
            for (final palette in OdinPalette.values)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: tile(
                    label: palette.isLight ? 'Light' : 'Dark',
                    selected: widget.appearance.palette == palette,
                    onTap: () => applyAppearance(
                      widget.appearance.copyWith(palette: palette),
                    ),
                    preview: Container(
                      width: 56,
                      height: 26,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: palette.background,
                        border: Border.all(color: palette.border),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.surface,
                          border: Border.all(color: palette.border),
                          borderRadius: BorderRadius.circular(2),
                        ),
                        child: Align(
                          alignment: Alignment.center,
                          child: Container(
                            width: 24,
                            height: 3,
                            color: palette.preset(0),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      section(
        'Accent color',
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = (constraints.maxWidth / 96).floor().clamp(2, 5);
            final width = (constraints.maxWidth - 6 * (columns - 1)) / columns;
            return Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (index, label) in [
                  ...accents.keys,
                  'Custom',
                ].indexed)
                  SizedBox(
                    width: width,
                    child: tile(
                      label: label,
                      selected: widget.appearance.preset == index,
                      onTap: index == OdinAppearance.customIndex
                          ? pickCustom
                          : () => applyAppearance(
                              widget.appearance.copyWith(preset: index),
                            ),
                      preview: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: index == OdinAppearance.customIndex
                              ? widget.appearance.custom
                              : context.odin.preset(index),
                          border: Border.all(color: context.odin.secondary),
                        ),
                        child: const SizedBox.square(dimension: 18),
                      ),
                    ),
                  ),
              ],
            );
          },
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
      if (OdinLayout.windows)
        SettingRow(
          'Interface scale',
          SettingChoice(widget.interfaceScale, {
            systemInterfaceScale: 'System default',
            for (
              var scale = minimumInterfaceScale;
              scale <= maximumInterfaceScale;
              scale += interfaceScaleStep
            )
              scale: '$scale%',
          }, (value) => widget.change(interfaceScalePreference, value!)),
          help: OdinLayout.windows
              ? 'Ctrl + Plus / Minus · Ctrl + 0 to reset'
              : null,
        ),
    ],
    more: [
      const SizedBox(height: 10),
      SettingSwitch(
        'Comfortable spacing',
        widget.comfortable,
        (value) => widget.change('comfortable', value ? 1 : 0),
      ),
      TextButton(
        onPressed: () async {
          await applyAppearance(
            widget.appearance.copyWith(preset: 0, palette: OdinPalette.dark),
          );
          await widget.change('comfortable', 0);
          await widget.change(
            completionStylePreference,
            CompletionStyle.classic.index,
          );
          if (OdinLayout.windows) {
            await widget.change(interfaceScalePreference, systemInterfaceScale);
          }
        },
        child: const Text('Reset appearance'),
      ),
    ],
  );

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
}
