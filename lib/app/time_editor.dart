import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'layout.dart';

Future<TimeOfDay?> pickOdinTime({
  required BuildContext context,
  required TimeOfDay initialTime,
}) async => (await editOdinTime(context, initialTime))?.time;

/// Null dismisses the editor. A result containing null explicitly clears time.
Future<({TimeOfDay? time})?> editOdinTime(
  BuildContext context,
  TimeOfDay initialTime, {
  bool reset = false,
}) => showDialog<({TimeOfDay? time})>(
  context: context,
  builder: (_) => _TimeEditor(initialTime, reset: reset),
);

class _TimeEditor extends StatefulWidget {
  const _TimeEditor(this.initial, {required this.reset});
  final TimeOfDay initial;
  final bool reset;

  @override
  State<_TimeEditor> createState() => _TimeEditorState();
}

class _TimeEditorState extends State<_TimeEditor> {
  late TimeOfDay time = widget.initial;
  late final bool use24 = MediaQuery.alwaysUse24HourFormatOf(context);
  late final hours = TextEditingController(text: _hourText(time.hour));
  late final minutes = TextEditingController(text: _pad(time.minute));
  final hourFocus = FocusNode();
  final minuteFocus = FocusNode();
  bool minuteMode = false;
  bool invalidHour = false;
  bool invalidMinute = false;

  late final hourInput = _ClockFieldInput(
    minimum: use24 ? 0 : 1,
    maximum: use24 ? 23 : 12,
    onEdit: (value) => _typed(false, value),
  );
  late final minuteInput = _ClockFieldInput(
    minimum: 0,
    maximum: 59,
    onEdit: (value) => _typed(true, value),
  );

  String _hourText(int hour) =>
      _pad(use24 ? hour : (hour % 12 == 0 ? 12 : hour % 12));

  @override
  void initState() {
    super.initState();
    hourFocus.addListener(() {
      if (hourFocus.hasFocus) {
        hourInput.reset();
        _selectField(false);
      }
    });
    minuteFocus.addListener(() {
      if (minuteFocus.hasFocus) {
        minuteInput.reset();
        _selectField(true);
      }
    });
  }

  @override
  void dispose() {
    hours.dispose();
    minutes.dispose();
    hourFocus.dispose();
    minuteFocus.dispose();
    super.dispose();
  }

  void _selectField(bool minute) {
    if (minuteMode != minute) setState(() => minuteMode = minute);
  }

  void _typed(bool minute, int? value) => setState(() {
    if (minute) {
      invalidMinute = value == null;
      if (value != null) time = time.replacing(minute: value);
    } else {
      invalidHour = value == null;
      if (value != null) {
        final hour = use24
            ? value
            : value % 12 + (time.period == DayPeriod.pm ? 12 : 0);
        time = time.replacing(hour: hour);
      }
    }
    if (value != null) minuteMode = minute;
  });

  void _choose(int value, {required bool advance}) => setState(() {
    if (minuteMode) {
      time = time.replacing(minute: value);
      minuteInput.reset();
      invalidMinute = false;
      minutes.text = _pad(value);
    } else {
      final hour = use24
          ? value
          : value + (time.period == DayPeriod.pm ? 12 : 0);
      time = time.replacing(hour: hour);
      hourInput.reset();
      invalidHour = false;
      hours.text = _hourText(hour);
      if (advance) minuteMode = true;
    }
  });

  void _confirm() {
    if (invalidHour || invalidMinute) return;
    Navigator.pop(context, (time: time));
  }

  Widget _field(bool minute, String label) {
    final selected = minuteMode == minute;
    final scheme = Theme.of(context).colorScheme;
    return TextField(
      key: ValueKey(minute ? 'time-minute-input' : 'time-hour-input'),
      controller: minute ? minutes : hours,
      focusNode: minute ? minuteFocus : hourFocus,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      selectAllOnFocus: true,
      textInputAction: minute ? TextInputAction.done : TextInputAction.next,
      onTap: () => _selectField(minute),
      inputFormatters: [minute ? minuteInput : hourInput],
      onSubmitted: (_) => minute ? _confirm() : minuteFocus.requestFocus(),
      style: Theme.of(context).textTheme.headlineSmall,
      decoration: InputDecoration(
        labelText: label,
        filled: selected,
        fillColor: scheme.primary.withValues(alpha: .13),
        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final local = MaterialLocalizations.of(context);
    final digital = Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        Row(
          spacing: 7,
          children: [
            Expanded(child: _field(false, local.timePickerHourLabel)),
            const Text(':'),
            Expanded(child: _field(true, local.timePickerMinuteLabel)),
          ],
        ),
        Semantics(
          liveRegion: true,
          child: SizedBox(
            height: 2 * MediaQuery.textScalerOf(context).scale(14),
            child: Text(
              [
                if (invalidHour)
                  use24
                      ? 'Hours must be between 00 and 23.'
                      : 'Hours must be between 01 and 12.',
                if (invalidMinute) 'Minutes must be between 00 and 59.',
              ].join('\n'),
              style: TextStyle(
                fontSize: 11,
                height: 1.15,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        ),
        if (!use24)
          SegmentedButton<DayPeriod>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: DayPeriod.am,
                label: Text(local.anteMeridiemAbbreviation),
              ),
              ButtonSegment(
                value: DayPeriod.pm,
                label: Text(local.postMeridiemAbbreviation),
              ),
            ],
            selected: {time.period},
            onSelectionChanged: (periods) => setState(() {
              time = time.replacing(
                hour:
                    time.hour % 12 + (periods.single == DayPeriod.pm ? 12 : 0),
              );
            }),
          ),
      ],
    );
    final selected = minuteMode
        ? time.minute
        : use24
        ? time.hour
        : time.hour % 12;
    final clock = _ClockDial(
      values: minuteMode
          ? [for (var minute = 0; minute < 60; minute += 5) minute]
          : [for (var hour = 0; hour < (use24 ? 24 : 12); hour++) hour],
      divisions: minuteMode ? 60 : 12,
      secondRing: !minuteMode && use24,
      selected: selected,
      label: (value) => minuteMode
          ? local.formatMinute(TimeOfDay(hour: 0, minute: value))
          : value == 0
          ? (use24 ? '00' : '12')
          : local.formatDecimal(value),
      onSelect: _choose,
    );
    final horizontal =
        OdinLayout.windows && MediaQuery.sizeOf(context).width >= 630;
    final fieldsAndDial = horizontal
        ? Row(
            spacing: 20,
            children: [
              Expanded(child: digital),
              SizedBox(width: 248, child: clock),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [digital, clock],
          );
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: SizedBox(
        width: horizontal ? 544 : 320,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              Text(
                local.timePickerDialHelpText,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: 5),
                  child: fieldsAndDial,
                ),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (widget.reset)
                    TextButton(
                      onPressed: () => Navigator.pop(context, (time: null)),
                      child: const Text('Reset'),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(local.cancelButtonLabel),
                  ),
                  FilledButton(
                    onPressed: _confirm,
                    child: Text(widget.reset ? 'Save' : local.okButtonLabel),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _pad(int value) => value.toString().padLeft(2, '0');

class _ClockFieldInput extends TextInputFormatter {
  _ClockFieldInput({
    required this.minimum,
    required this.maximum,
    required this.onEdit,
  });

  final int minimum, maximum;
  final void Function(int?) onEdit;

  // The actual edit can contain zero, one or two digits. The field always
  // displays a valid two-digit value, so its prefix may be presentation only.
  int _padding = 0;
  static final _digits = RegExp(r'^[0-9]{0,2}$');

  void reset() => _padding = 0;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final old = oldValue.text;
    final next = newValue.text;
    if (old == next) return newValue;

    final selection = oldValue.selection;
    final caret = newValue.selection.extentOffset;
    var start = 0;
    var end = old.length;
    final selected = selection.isValid && !selection.isCollapsed;
    if (!selected ||
        !next.startsWith(old.substring(0, selection.start)) ||
        !next.endsWith(old.substring(selection.end))) {
      // Prefer the unchanged suffix after the new caret. This distinguishes
      // Delete and Backspace even when both displayed digits are identical.
      var suffix = 0;
      final trailing = next.length - (caret < 0 ? next.length : caret);
      while (suffix < trailing &&
          suffix < old.length &&
          next[next.length - 1 - suffix] == old[old.length - 1 - suffix]) {
        suffix++;
      }
      end -= suffix;
      while (start < end &&
          start < next.length - suffix &&
          old[start] == next[start]) {
        start++;
      }
    } else {
      start = selection.start;
      end = selection.end;
    }

    final inserted = next.substring(start, next.length - (old.length - end));
    final digits =
        old.substring(0, start).replaceRange(0, math.min(start, _padding), '') +
        inserted +
        old.substring(math.max(end, _padding));
    final parsed = _digits.hasMatch(digits) ? int.tryParse(digits) : null;
    final deletion = inserted.isEmpty && old.length > next.length;
    final empty = digits.isEmpty || (deletion && parsed == 0 && minimum == 1);
    final value = empty ? minimum : parsed;
    if (value == null || value < minimum || value > maximum) {
      onEdit(null);
      return oldValue;
    }

    final logicalCaret = math.max(0, start - _padding) + inserted.length;
    _padding = empty ? 2 : 2 - digits.length;
    final offset = empty ? 2 : _padding + logicalCaret;
    onEdit(value);
    return TextEditingValue(
      text: _pad(value),
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

class _ClockDial extends StatelessWidget {
  const _ClockDial({
    required this.values,
    required this.divisions,
    required this.secondRing,
    required this.selected,
    required this.label,
    required this.onSelect,
  });

  final List<int> values;
  final int divisions, selected;
  final bool secondRing;
  final String Function(int) label;
  final void Function(int, {required bool advance}) onSelect;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1,
    child: LayoutBuilder(
      builder: (context, box) {
        final scheme = Theme.of(context).colorScheme;
        final theme = TimePickerTheme.of(context);
        final radius = box.maxWidth / 2;
        final center = Offset(radius, radius);
        final outer = radius * .79;
        final inner = radius * .51;
        final knob = (radius * .15).clamp(12.0, 20.0);
        final handColor = theme.dialHandColor ?? scheme.primary;

        Offset point(int value) {
          final angle = 2 * math.pi * (value % divisions) / divisions;
          final distance = secondRing && value >= 12 ? inner : outer;
          return Offset(math.sin(angle), -math.cos(angle)) * distance;
        }

        void select(Offset position, {required bool advance}) {
          final offset = position - center;
          if (offset.distance < radius * .20 || offset.distance > radius) {
            return;
          }
          final angle = math.atan2(offset.dx, -offset.dy);
          final tick = (angle * divisions / (2 * math.pi)).round() % divisions;
          onSelect(
            tick +
                (secondRing && offset.distance < (inner + outer) / 2 ? 12 : 0),
            advance: advance,
          );
        }

        return GestureDetector(
          key: const ValueKey('time-clock-dial'),
          behavior: HitTestBehavior.opaque,
          onTapUp: (event) => select(event.localPosition, advance: true),
          onPanUpdate: (event) => select(event.localPosition, advance: false),
          onPanEnd: (event) => select(event.localPosition, advance: true),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color:
                  theme.dialBackgroundColor ?? scheme.surfaceContainerHighest,
              shape: BoxShape.circle,
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _ClockHand(point(selected), knob, handColor),
                  ),
                ),
                for (final value in values)
                  Positioned(
                    left: center.dx + point(value).dx - knob,
                    top: center.dy + point(value).dy - knob,
                    width: knob * 2,
                    height: knob * 2,
                    child: Semantics(
                      label: label(value),
                      button: true,
                      selected: value == selected,
                      onTap: () => onSelect(value, advance: true),
                      excludeSemantics: true,
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label(value),
                            style: TextStyle(
                              fontSize: secondRing && value >= 12 ? 13 : 15,
                              color: value == selected
                                  ? scheme.onPrimary
                                  : scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _ClockHand extends CustomPainter {
  const _ClockHand(this.end, this.radius, this.color);
  final Offset end;
  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final paint = Paint()..color = color;
    canvas.drawLine(center, center + end, paint..strokeWidth = 2);
    canvas.drawCircle(center, 3, paint);
    canvas.drawCircle(center + end, radius, paint);
  }

  @override
  bool shouldRepaint(_ClockHand oldDelegate) =>
      end != oldDelegate.end ||
      radius != oldDelegate.radius ||
      color != oldDelegate.color;
}
