import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'digital_input.dart';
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
  late final hours = TextEditingController(
    text: twoDigits(_displayHour(time.hour)),
  );
  late final minutes = TextEditingController(text: twoDigits(time.minute));
  final hourFocus = FocusNode();
  final minuteFocus = FocusNode();
  bool minuteMode = false;
  bool unset = false;
  bool invalidHour = false;
  bool invalidMinute = false;

  late final hourInput = DigitalInput(
    bounds: [(min: use24 ? 0 : 1, max: use24 ? 23 : 12)],
    onEdit: (values, {required rejected}) => _typed(false, values?.single),
  );
  late final minuteInput = DigitalInput(
    bounds: const [(min: 0, max: 59)],
    onEdit: (values, {required rejected}) => _typed(true, values?.single),
  );

  int _displayHour(int hour) =>
      use24 ? hour : (hour % 12 == 0 ? 12 : hour % 12);

  @override
  void initState() {
    super.initState();
    hourFocus.addListener(() {
      if (hourFocus.hasFocus) {
        _selectField(false);
      }
    });
    minuteFocus.addListener(() {
      if (minuteFocus.hasFocus) {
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
    if (value == null) {
      if (minute) {
        invalidMinute = true;
      } else {
        invalidHour = true;
      }
      return;
    }
    _acceptTime();
    if (minute) {
      time = time.replacing(minute: value);
    } else {
      final hour = use24
          ? value
          : value % 12 + (time.period == DayPeriod.pm ? 12 : 0);
      time = time.replacing(hour: hour);
    }
    minuteMode = minute;
  });

  void _acceptTime() {
    unset = false;
    invalidHour = false;
    invalidMinute = false;
  }

  void _choose(int value, {required bool advance}) {
    // The dial owns this edit. A previously focused field must release its
    // input connection when the dial advances to the next component.
    hourFocus.unfocus();
    minuteFocus.unfocus();
    setState(() {
      _acceptTime();
      if (minuteMode) {
        time = time.replacing(minute: value);
        minuteInput.write(minutes, [value]);
      } else {
        final hour = use24
            ? value
            : value + (time.period == DayPeriod.pm ? 12 : 0);
        time = time.replacing(hour: hour);
        hourInput.write(hours, [_displayHour(hour)]);
        if (advance) minuteMode = true;
      }
    });
  }

  void _reset() {
    hourFocus.unfocus();
    minuteFocus.unfocus();
    setState(() {
      _acceptTime();
      unset = true;
      minuteMode = false;
      time = const TimeOfDay(hour: 0, minute: 0);
      hourInput.write(hours, [_displayHour(time.hour)], emptyDraft: true);
      minuteInput.write(minutes, [0], emptyDraft: true);
    });
  }

  void _confirm() => Navigator.pop(context, (time: unset ? null : time));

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
                if (unset && !invalidHour && !invalidMinute) 'Time unset',
              ].join('\n'),
              style: TextStyle(
                fontSize: 11,
                height: 1.15,
                color: invalidHour || invalidMinute
                    ? Theme.of(context).colorScheme.error
                    : Theme.of(context).colorScheme.onSurfaceVariant,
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
              _acceptTime();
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
    final clock = OdinClockDial(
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
                    TextButton(onPressed: _reset, child: const Text('Reset')),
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

class OdinClockDial extends StatelessWidget {
  const OdinClockDial({
    required this.values,
    required this.divisions,
    required this.secondRing,
    required this.selected,
    required this.label,
    required this.onSelect,
    super.key,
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
