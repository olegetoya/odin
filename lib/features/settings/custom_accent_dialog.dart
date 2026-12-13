import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../trackers/habit_line.dart';
import '../trackers/tracker.dart';

class CustomAccentDialog extends StatefulWidget {
  const CustomAccentDialog(
    this.appearance, {
    required this.comfortable,
    super.key,
  });
  final OdinAppearance appearance;
  final bool comfortable;

  @override
  State<CustomAccentDialog> createState() => _CustomAccentDialogState();
}

class _CustomAccentDialogState extends State<CustomAccentDialog> {
  late final initialColor =
      widget.appearance.custom ?? widget.appearance.accent;
  late Color? raw = initialColor;
  late HSVColor hsv = HSVColor.fromColor(initialColor);
  late bool doNotAdjust = widget.appearance.doNotAdjust;
  late final hex = TextEditingController(text: colorHex(initialColor));
  bool confirming = false;

  @override
  void dispose() {
    hex.dispose();
    super.dispose();
  }

  void readHex(String input) {
    final text = input.trim().replaceFirst('#', '');
    final value = RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(text)
        ? int.parse(text, radix: 16)
        : null;
    setState(() {
      raw = value == null ? null : Color(0xff000000 | value);
      if (raw case final color?) {
        final next = HSVColor.fromColor(color);
        hsv = next.saturation == 0 ? next.withHue(hsv.hue) : next;
      }
    });
  }

  void update(HSVColor next) {
    setState(() {
      hsv = next;
      raw = Color(next.toColor().toARGB32());
      final value = colorHex(raw!);
      hex.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    });
  }

  Future<void> apply() async {
    final color = raw;
    if (color == null || confirming) return;
    if (doNotAdjust && widget.appearance.palette.minimumContrast(color) < 2) {
      confirming = true;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          insetPadding: odinEditorInsets,
          shape: odinEditorShape,
          scrollable: true,
          title: const Text('Apply anyway?'),
          contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              const Text(
                'The selected color may make parts of the interface difficult to read.',
              ),
              Text(
                'Your eyes. Your rules. Your consequences.',
                style: TextStyle(
                  color: context.odin.secondary,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Apply'),
            ),
          ],
        ),
      );
      confirming = false;
      if (!mounted || accepted != true) return;
    }
    Navigator.pop(
      context,
      widget.appearance.copyWith(
        preset: OdinAppearance.customIndex,
        custom: color,
        doNotAdjust: doNotAdjust,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.appearance.palette;
    final selected = raw;
    final effective = selected == null || doNotAdjust
        ? selected
        : correctedAccent(selected, palette);
    return AlertDialog(
      insetPadding: odinEditorInsets,
      shape: odinEditorShape,
      title: const Text('Custom accent'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              _ColorPickerArea(
                label: 'Saturation and value',
                position: Offset(hsv.saturation, 1 - hsv.value),
                height: 128,
                onChanged: (point) => update(
                  hsv.withSaturation(point.dx).withValue(1 - point.dy),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.white,
                        HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor(),
                      ],
                    ),
                  ),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.black],
                      ),
                    ),
                  ),
                ),
              ),
              _ColorPickerArea(
                label: 'Hue',
                position: Offset(hsv.hue / 360, .5),
                height: 32,
                horizontal: true,
                onChanged: (point) => update(hsv.withHue(point.dx * 360)),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        for (var hue = 0.0; hue <= 360; hue += 60)
                          HSVColor.fromAHSV(1, hue, 1, 1).toColor(),
                      ],
                    ),
                  ),
                ),
              ),
              Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: TextField(
                      controller: hex,
                      autocorrect: false,
                      keyboardType: TextInputType.visiblePassword,
                      decoration: InputDecoration(
                        labelText: 'HEX',
                        errorText: selected == null
                            ? 'Enter six hexadecimal digits'
                            : null,
                      ),
                      onChanged: readHex,
                      onSubmitted: (_) => apply(),
                    ),
                  ),
                  Semantics(
                    label: 'Original color',
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: selected ?? palette.raised,
                        border: Border.all(color: palette.secondary),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ],
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: Theme.of(context).colorScheme.onSurface,
                checkColor: palette.surface,
                title: const Text('Do not adjust'),
                subtitle: const Text(
                  'Use the exact color without automatic contrast correction.',
                ),
                value: doNotAdjust,
                onChanged: (value) => setState(() => doNotAdjust = value!),
              ),
              if (effective != null && effective != selected)
                Text('Adjusted for readability: ${colorHex(effective)}'),
              if (effective != null) ...[
                const Text('Live preview'),
                Theme(
                  data: obsidian(
                    effective,
                    widget.comfortable,
                    palette: palette,
                  ),
                  child: _habitPreview,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: selected == null ? null : apply,
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

final _habitPreview = _weeklyHabitPreview();

Widget _weeklyHabitPreview() {
  final start = DateTime(2026, 1, 5);
  final day = localDay(start, 16);
  final tracker = Tracker(
    id: 'preview',
    title: 'Read a book',
    kind: TrackerKind.weekly,
    icon: TrackerIcon.book,
    unit: TrackerUnit.unitless,
    start: start,
    revision: '',
  );
  return IgnorePointer(
    child: HabitLine(
      tracker: tracker,
      day: day,
      today: day,
      data: TrackerSnapshot(
        trackers: [tracker],
        entries: {
          tracker.id: {
            for (final offset in [0, 2, 4, 7, 9, 11, 14, 16])
              localDay(start, offset): const TrackerEntry(true),
          },
        },
        goals: {
          tracker.id: [TrackerGoal(start, 3, 0, 0, null)],
        },
        illness: const [],
      ),
      onTrackersPage: true,
    ),
  );
}

class _ColorPickerArea extends StatefulWidget {
  const _ColorPickerArea({
    required this.label,
    required this.position,
    required this.height,
    required this.onChanged,
    required this.child,
    this.horizontal = false,
  });
  final String label;
  final Offset position;
  final double height;
  final ValueChanged<Offset> onChanged;
  final Widget child;
  final bool horizontal;

  @override
  State<_ColorPickerArea> createState() => _ColorPickerAreaState();
}

class _ColorPickerAreaState extends State<_ColorPickerArea> {
  final focus = FocusNode();

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  Offset bounded(Offset point) => Offset(
    point.dx.clamp(0, 1).toDouble(),
    widget.horizontal ? .5 : point.dy.clamp(0, 1).toDouble(),
  );

  void move(Offset point) => widget.onChanged(bounded(point));

  String describe(Offset point) {
    final Offset(:dx, :dy) = bounded(point);
    return widget.horizontal
        ? '${(dx * 360).round()} degrees'
        : '${(dx * 100).round()}% saturation, ${((1 - dy) * 100).round()}% value';
  }

  void choose(Offset pixels) {
    final box = context.findRenderObject()! as RenderBox;
    move(Offset(pixels.dx / box.size.width, pixels.dy / box.size.height));
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    value: describe(widget.position),
    increasedValue: describe(widget.position + const Offset(.04, 0)),
    decreasedValue: describe(widget.position - const Offset(.04, 0)),
    onIncrease: () => move(widget.position + const Offset(.04, 0)),
    onDecrease: () => move(widget.position - const Offset(.04, 0)),
    child: Focus(
      focusNode: focus,
      onFocusChange: (_) => setState(() {}),
      onKeyEvent: (_, event) {
        if (event is KeyUpEvent) return KeyEventResult.ignored;
        final delta = switch (event.logicalKey) {
          LogicalKeyboardKey.arrowRight => const Offset(.02, 0),
          LogicalKeyboardKey.arrowLeft => const Offset(-.02, 0),
          LogicalKeyboardKey.arrowUp when !widget.horizontal => const Offset(
            0,
            -.02,
          ),
          LogicalKeyboardKey.arrowDown when !widget.horizontal => const Offset(
            0,
            .02,
          ),
          _ => null,
        };
        if (delta == null) return KeyEventResult.ignored;
        move(widget.position + delta);
        return KeyEventResult.handled;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) {
          focus.requestFocus();
          choose(details.localPosition);
        },
        onPanStart: (details) => choose(details.localPosition),
        onPanUpdate: (details) => choose(details.localPosition),
        child: SizedBox(
          width: double.infinity,
          height: widget.height,
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: widget.child,
              ),
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: focus.hasFocus
                          ? context.odin.text
                          : context.odin.border,
                      width: focus.hasFocus ? 2 : 1,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              Align(
                alignment: Alignment(
                  widget.position.dx * 2 - 1,
                  widget.position.dy * 2 - 1,
                ),
                child: IgnorePointer(
                  child: Container(
                    width: 14,
                    height: 14,
                    padding: const EdgeInsets.all(1),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.black),
                    ),
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.fromBorderSide(
                          BorderSide(color: Colors.white, width: 2),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
