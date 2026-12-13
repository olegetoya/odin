import 'package:material_ui/material_ui.dart';

import '../../app/digital_input.dart';
import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../app/time_editor.dart';

Future<({int? minutes})?> editTrackerTime(
  BuildContext context,
  int? value, {
  required bool duration,
}) => showDialog<({int? minutes})>(
  context: context,
  builder: (_) => _TrackerTimeDialog(value, duration),
);

class _TrackerTimeDialog extends StatefulWidget {
  const _TrackerTimeDialog(this.value, this.duration);

  final int? value;
  final bool duration;

  @override
  State<_TrackerTimeDialog> createState() => _TrackerTimeDialogState();
}

class _TrackerTimeDialogState extends State<_TrackerTimeDialog> {
  final _editor = _DigitHighlight();
  final _focus = FocusNode();
  late final _local = MaterialLocalizations.of(context);
  late final _range = widget.duration
      ? HourMinuteRange.duration
      : MediaQuery.alwaysUse24HourFormatOf(context)
      ? HourMinuteRange.clock24
      : HourMinuteRange.clock12;
  late final _input = HourMinuteInput(_range, _typed);
  late int? _draft;
  late TimeOfDay _time;
  bool _ready = false;
  bool _minuteMode = false;
  bool _rejected = false;
  bool _partial = false;
  bool _writing = false;
  bool _pointerFocus = false;
  int _lastOffset = 0;
  int _wheelGeneration = 0;

  bool get _use24 => _range == HourMinuteRange.clock24;
  int get _hour => _use24 ? _time.hour : (_time.hour + 11) % 12 + 1;
  int get _dialHour => _use24 ? _time.hour : _time.hour % 12;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    _ready = true;
    _time = widget.duration || widget.value == null
        ? TimeOfDay.now()
        : TimeOfDay(hour: widget.value! ~/ 60, minute: widget.value! % 60);
    _draft = widget.duration
        ? widget.value ?? 0
        : _time.hour * 60 + _time.minute;
    if (OdinLayout.windows) {
      _write();
      _editor.addListener(_selectDigit);
      _focus.addListener(_focusChanged);
    }
  }

  @override
  void dispose() {
    _editor.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _focusChanged() {
    if (!_focus.hasFocus) return;
    final pointer = _pointerFocus;
    _pointerFocus = false;
    _input.replaceFromStart = !pointer;
    if (pointer) return;
    _editor.selection = const TextSelection.collapsed(offset: 0);
    if (_minuteMode) setState(() => _minuteMode = false);
  }

  void _selectDigit() {
    final selection = _editor.selection;
    if (_writing || !_focus.hasFocus || !selection.isValid) return;
    var offset = selection.extentOffset;
    if (selection.isCollapsed && offset == 2) {
      offset = _lastOffset < 2 ? 3 : 1;
      _editor.selection = TextSelection.collapsed(offset: offset);
    }
    _lastOffset = offset;
    if (!widget.duration && _minuteMode != (offset >= 3)) {
      setState(() => _minuteMode = offset >= 3);
    }
  }

  String _digits(int value) =>
      '${twoDigits(value ~/ 60)}:${twoDigits(value % 60)}';
  String? get _display => _draft == null
      ? null
      : widget.duration
      ? _digits(_draft!)
      : _digits(_hour * 60 + _time.minute);

  void _write() {
    _writing = true;
    _editor.value = TextEditingValue(
      text: _display ?? HourMinuteInput.empty,
      selection: TextSelection.collapsed(offset: _minuteMode ? 3 : 0),
    );
    _lastOffset = _minuteMode ? 3 : 0;
    _writing = false;
  }

  void _typed(int? value, {required bool rejected}) => setState(() {
    _rejected = rejected;
    if (rejected) return;
    _partial = value == null;
    if (value == null) return;
    if (widget.duration) {
      _draft = value;
    } else {
      final hour = value ~/ 60;
      _time = TimeOfDay(
        hour: _use24
            ? hour
            : hour % 12 + (_time.period == DayPeriod.pm ? 12 : 0),
        minute: value % 60,
      );
      _draft = _time.hour * 60 + _time.minute;
    }
  });

  void _useDial(TimeOfDay time, bool minuteMode) {
    _focus.unfocus();
    setState(() {
      _time = time;
      _minuteMode = minuteMode;
      _draft = time.hour * 60 + time.minute;
      _rejected = _partial = false;
      if (OdinLayout.windows) _write();
    });
  }

  void _selectTime(int value, {required bool advance}) {
    if (_minuteMode) {
      _useDial(_time.replacing(minute: value), true);
    } else {
      final hour = value + (!_use24 && _time.period == DayPeriod.pm ? 12 : 0);
      _useDial(_time.replacing(hour: hour), advance);
    }
  }

  int _stepDial(int step) => _minuteMode
      ? (_time.minute + step) % 60
      : (_dialHour + step) % (_use24 ? 24 : 12);

  String _spokenDialValue(int value) =>
      twoDigits(!_minuteMode && !_use24 && value == 0 ? 12 : value);

  void _reset() {
    _focus.unfocus();
    setState(() {
      _draft = null;
      _time = const TimeOfDay(hour: 0, minute: 0);
      _minuteMode = _rejected = _partial = false;
      _wheelGeneration++;
      if (OdinLayout.windows) _write();
    });
  }

  void _save() => Navigator.pop(context, (minutes: _draft));

  Widget _mobileClockHeader() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    spacing: 6,
    children: [
      for (final (minute, value, label) in [
        (false, _hour, _local.timePickerHourLabel),
        (true, _time.minute, _local.timePickerMinuteLabel),
      ]) ...[
        if (minute) const Text(':', style: TextStyle(fontSize: 24)),
        Semantics(
          label: label,
          selected: minute == _minuteMode,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(64, 48),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
              side: BorderSide(
                color: minute == _minuteMode
                    ? Theme.of(context).colorScheme.primary
                    : context.odin.border,
              ),
              foregroundColor: minute == _minuteMode
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.onSurface,
            ),
            onPressed: () => setState(() => _minuteMode = minute),
            child: Text(
              _draft == null ? '––' : twoDigits(value),
              style: const TextStyle(
                fontSize: 26,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ],
    ],
  );

  Widget _digital() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Listener(
        onPointerDown: (_) {
          if (!_focus.hasFocus) _pointerFocus = true;
          _input.replaceFromStart = false;
        },
        child: TextField(
          key: const ValueKey('tracker-hour-minute-input'),
          autofocus: true,
          focusNode: _focus,
          controller: _editor,
          selectAllOnFocus: false,
          keyboardType: TextInputType.datetime,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 28,
            fontFeatures: [FontFeature.tabularFigures()],
            letterSpacing: 4,
          ),
          decoration: InputDecoration(
            labelText: widget.duration ? 'Hours and minutes' : 'Time',
            errorMaxLines: 3,
            errorText: _rejected
                ? '${widget.duration ? 'Enter 00:00–24:00.' : 'Enter a valid time.'} '
                      'Save keeps ${_display ?? 'the value unset'}.'
                : null,
            helperText: _partial
                ? 'Save keeps ${_display ?? 'the value unset'}.'
                : null,
          ),
          inputFormatters: [_input],
          onSubmitted: (_) => _save(),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    child: SizedBox(
      width: widget.duration && OdinLayout.windows ? 324 : 348,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            Text(
              widget.duration ? 'Set duration' : 'Set time',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(top: 5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    if (OdinLayout.windows)
                      _digital()
                    else if (widget.duration)
                      _DurationWheels(
                        key: ValueKey(_wheelGeneration),
                        value: _draft,
                        onChanged: (value) => setState(() => _draft = value),
                      )
                    else
                      _mobileClockHeader(),
                    if (!widget.duration && !_use24)
                      SegmentedButton<DayPeriod>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                            value: DayPeriod.am,
                            label: Text(_local.anteMeridiemAbbreviation),
                          ),
                          ButtonSegment(
                            value: DayPeriod.pm,
                            label: Text(_local.postMeridiemAbbreviation),
                          ),
                        ],
                        selected: {_time.period},
                        onSelectionChanged: (periods) => _useDial(
                          _time.replacing(
                            hour:
                                _time.hour % 12 +
                                (periods.single == DayPeriod.pm ? 12 : 0),
                          ),
                          _minuteMode,
                        ),
                      ),
                    if (!widget.duration)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 250),
                        child: Semantics(
                          label: _minuteMode
                              ? _local.timePickerMinuteLabel
                              : _local.timePickerHourLabel,
                          value: _draft == null
                              ? 'Unset'
                              : twoDigits(_minuteMode ? _time.minute : _hour),
                          increasedValue: _spokenDialValue(_stepDial(1)),
                          decreasedValue: _spokenDialValue(_stepDial(-1)),
                          onIncrease: () =>
                              _selectTime(_stepDial(1), advance: false),
                          onDecrease: () =>
                              _selectTime(_stepDial(-1), advance: false),
                          child: OdinClockDial(
                            values: _minuteMode
                                ? [
                                    for (
                                      var minute = 0;
                                      minute < 60;
                                      minute += 5
                                    )
                                      minute,
                                  ]
                                : [
                                    for (
                                      var hour = 0;
                                      hour < (_use24 ? 24 : 12);
                                      hour++
                                    )
                                      hour,
                                  ],
                            divisions: _minuteMode ? 60 : 12,
                            secondRing: !_minuteMode && _use24,
                            selected: _minuteMode ? _time.minute : _dialHour,
                            label: (value) => _minuteMode
                                ? twoDigits(value)
                                : value == 0
                                ? (_use24 ? '00' : '12')
                                : _local.formatDecimal(value),
                            onSelect: _selectTime,
                          ),
                        ),
                      ),
                    if (_draft == null && !_partial && !_rejected)
                      Text(widget.duration ? 'Duration unset' : 'Time unset'),
                  ],
                ),
              ),
            ),
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              spacing: 6,
              overflowSpacing: 4,
              children: [
                TextButton(onPressed: _reset, child: const Text('Reset')),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(onPressed: _save, child: const Text('Save')),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _DigitHighlight extends TextEditingController {
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final offset = selection.extentOffset;
    if (!selection.isCollapsed ||
        offset < 0 ||
        offset >= text.length ||
        offset == 2) {
      return TextSpan(text: text, style: style);
    }
    final accent = Theme.of(context).colorScheme.primary;
    return TextSpan(
      style: style,
      children: [
        TextSpan(text: text.substring(0, offset)),
        TextSpan(
          text: text[offset],
          style: TextStyle(
            color: accent,
            decoration: TextDecoration.underline,
            decorationColor: accent,
          ),
        ),
        TextSpan(text: text.substring(offset + 1)),
      ],
    );
  }
}

class _DurationWheels extends StatefulWidget {
  const _DurationWheels({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final int? value;
  final ValueChanged<int> onChanged;

  @override
  State<_DurationWheels> createState() => _DurationWheelsState();
}

class _DurationWheelsState extends State<_DurationWheels> {
  late final _hours = FixedExtentScrollController(
    initialItem: (widget.value ?? 0) ~/ 60,
  );
  late var _minutes = FixedExtentScrollController(
    initialItem: (widget.value ?? 0) % 60,
  );
  late int hour = (widget.value ?? 0) ~/ 60;
  late int minute = (widget.value ?? 0) % 60;
  static const _extent = 46.0;

  @override
  void dispose() {
    _hours.dispose();
    _minutes.dispose();
    super.dispose();
  }

  Widget _wheel({required bool minutes}) {
    final colors = Theme.of(context).colorScheme;
    final label = minutes ? 'Minutes' : 'Hours';
    final selected = minutes ? minute : hour;
    final enabled = !minutes || hour < 24;
    void choose(int index) {
      if (minutes && hour == 24) return;
      if (minutes) {
        minute = index;
      } else {
        final wasDisabled = hour == 24;
        hour = index;
        if (hour == 24) {
          minute = 0;
        } else if (wasDisabled) {
          _minutes.dispose();
          _minutes = FixedExtentScrollController();
        }
      }
      widget.onChanged(hour * 60 + minute);
    }

    Widget number(int index) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.value == null && index == selected && enabled
          ? () => choose(index)
          : null,
      child: Center(
        child: Text(
          twoDigits(index),
          style: TextStyle(
            fontSize: 23,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: enabled && index == selected && widget.value != null
                ? colors.primary
                : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
    return Expanded(
      child: Semantics(
        label: label,
        enabled: enabled,
        child: enabled
            ? ListWheelScrollView.useDelegate(
                key: ValueKey(label),
                itemExtent: _extent,
                physics: const FixedExtentScrollPhysics(
                  parent: ClampingScrollPhysics(),
                ),
                controller: minutes ? _minutes : _hours,
                onSelectedItemChanged: choose,
                overAndUnderCenterOpacity: .5,
                childDelegate: minutes
                    ? ListWheelChildLoopingListDelegate(
                        children: List.generate(60, number),
                      )
                    : ListWheelChildBuilderDelegate(
                        builder: (_, index) => number(index),
                        childCount: 25,
                      ),
              )
            : number(0),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      spacing: 5,
      children: [
        const Row(
          children: [
            Expanded(child: Center(child: Text('Hours'))),
            Expanded(child: Center(child: Text('Minutes'))),
          ],
        ),
        SizedBox(
          height: _extent * 5,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: Container(
                  height: _extent,
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: widget.value == null
                          ? context.odin.border
                          : colors.primary,
                    ),
                  ),
                ),
              ),
              Row(children: [_wheel(minutes: false), _wheel(minutes: true)]),
            ],
          ),
        ),
      ],
    );
  }
}
