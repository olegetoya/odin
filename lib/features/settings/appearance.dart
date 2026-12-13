import 'dart:math' as math;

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
      builder: (context) => CustomAccentDialog(
        widget.appearance,
        comfortable: widget.comfortable,
      ),
    );
    if (choice != null && mounted) await applyAppearance(choice);
  }

  static final _accentNames = [...accents.keys, 'Custom'];

  Widget _themeSwitch(BuildContext context) {
    final palette = widget.appearance.palette;
    final light = palette.isLight;
    final accent = Theme.of(context).colorScheme.primary;
    final needsContrast = contrast(accent, palette.surface) < 2;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.dark_mode_outlined,
          size: 18,
          color: light ? palette.secondary : palette.text,
        ),
        Semantics(
          label: 'Theme',
          value: light ? 'Light' : 'Dark',
          child: Switch(
            value: light,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            activeTrackColor: needsContrast ? palette.text : null,
            activeThumbColor: needsContrast ? palette.surface : null,
            onChanged: (value) => applyAppearance(
              widget.appearance.copyWith(
                palette: value ? OdinPalette.light : OdinPalette.dark,
              ),
            ),
          ),
        ),
        Icon(
          Icons.light_mode_outlined,
          size: 18,
          color: light ? palette.text : palette.secondary,
        ),
      ],
    );
  }

  Color _swatchColor(int index) => index == OdinAppearance.customIndex
      ? widget.appearance.accent
      : widget.appearance.palette.preset(index);

  Widget _swatch(int index) {
    if (index == OdinAppearance.customIndex && !widget.appearance.isCustom) {
      return Center(
        widthFactor: 1,
        heightFactor: 1,
        child: CustomPaint(
          size: const Size.square(16),
          painter: _CustomSwatch(widget.appearance.palette),
        ),
      );
    }
    return CircleAvatar(radius: 8, backgroundColor: _swatchColor(index));
  }

  Future<void> _selectAccent(int index) => index == OdinAppearance.customIndex
      ? pickCustom()
      : applyAppearance(widget.appearance.copyWith(preset: index));

  Future<void> _pickAccent() async {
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
              for (final (index, label) in _accentNames.indexed)
                ChoiceChip(
                  avatar: _swatch(index),
                  label: Text(label),
                  selected: widget.appearance.preset == index,
                  onSelected: (_) => Navigator.pop(context, index),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice != null && mounted) await _selectAccent(choice);
  }

  @override
  Widget build(BuildContext context) => SettingsSection(
    'Appearance',
    [
      SettingRow('Theme', _themeSwitch(context)),
      LayoutBuilder(
        builder: (context, box) {
          final wide = OdinLayout.windows && box.maxWidth >= 700;
          return SettingRow(
            'Accent color',
            wide
                ? Wrap(
                    children: [
                      for (final (index, label) in _accentNames.indexed)
                        IconButton(
                          tooltip: label,
                          isSelected: widget.appearance.preset == index,
                          onPressed: () => _selectAccent(index),
                          icon: _swatch(index),
                          selectedIcon: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: _swatchColor(index)),
                            ),
                            child: _swatch(index),
                          ),
                        ),
                    ],
                  )
                : TextButton.icon(
                    onPressed: _pickAccent,
                    icon: _swatch(widget.appearance.preset),
                    label: Text(_accentNames[widget.appearance.preset]),
                  ),
            controlFlex: wide ? 2 : 1,
          );
        },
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

class _CustomSwatch extends CustomPainter {
  const _CustomSwatch(this.palette);

  final OdinPalette palette;
  static const _sectors = [1, 2, 6, 4, 0, 5];

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    const sweep = math.pi / 3;
    final paint = Paint();
    for (final (sector, preset) in _sectors.indexed) {
      canvas.drawArc(
        rect,
        -math.pi / 2 + sector * sweep,
        sweep,
        true,
        paint..color = palette.preset(preset),
      );
    }
  }

  @override
  bool shouldRepaint(_CustomSwatch oldDelegate) =>
      oldDelegate.palette != palette;
}
