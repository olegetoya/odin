import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../tasks/task_dialogs.dart';
import 'tracker.dart';

/// Edits a single tracker value. The caller owns persistence and the day.
class TrackerValueInput extends StatefulWidget {
  const TrackerValueInput({
    required this.tracker,
    required this.value,
    required this.onSave,
    required this.onAdjust,
    required this.onToggle,
    this.limit,
    super.key,
  });

  final Tracker tracker;
  final Object? value;
  final num? limit;
  final ValueChanged<Object?> onSave;

  /// Applies a relative step to the latest stored value.
  final ValueChanged<int> onAdjust;
  final VoidCallback onToggle;

  @override
  State<TrackerValueInput> createState() => _TrackerValueInputState();
}

class _TrackerValueInputState extends State<TrackerValueInput> {
  final _primary = TextEditingController();
  final _minutes = TextEditingController();
  Timer? _timer;
  bool _dirty = false;
  bool _focused = false;
  String? _error;
  double? _sliding;
  Object? _submitted;
  String _committedText = '';

  Tracker get tracker => widget.tracker;
  TrackerKind get kind => tracker.kind;

  @override
  void initState() {
    super.initState();
    _writeFields(widget.value);
    if (kind == TrackerKind.text) _primary.addListener(_textChanged);
  }

  bool get _composing => !_primary.value.composing.isCollapsed;

  void _textChanged() {
    final text = _primary.text;
    if (_composing || text == _committedText) return;
    _committedText = text;
    _changed(text);
  }

  @override
  void didUpdateWidget(TrackerValueInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value &&
        !_dirty &&
        !_composing &&
        (!_focused || widget.value != _submitted)) {
      _error = null;
      _writeFields(widget.value);
    }
  }

  @override
  void dispose() {
    _flush(showError: false);
    _primary.dispose();
    _minutes.dispose();
    super.dispose();
  }

  void _writeFields(Object? value) {
    if (kind == TrackerKind.duration) {
      final minutes = value as int?;
      _primary.text = minutes == null ? '' : (minutes ~/ 60).toString();
      _minutes.text = minutes == null ? '' : (minutes % 60).toString();
    } else {
      final text = value is num ? _number(value) : value?.toString() ?? '';
      if (kind == TrackerKind.text) _committedText = text;
      _primary.text = text;
    }
  }

  ({Object? value, String? error}) _parse() {
    final text = (kind == TrackerKind.text ? _committedText : _primary.text)
        .trim();
    if (kind == TrackerKind.duration) {
      final minuteText = _minutes.text.trim();
      if (text.isEmpty && minuteText.isEmpty) return (value: null, error: null);
      final hours = text.isEmpty ? 0 : int.tryParse(text);
      final minutes = minuteText.isEmpty ? 0 : int.tryParse(minuteText);
      if (hours == null ||
          hours < 0 ||
          hours > 24 ||
          minutes == null ||
          minutes < 0 ||
          minutes > 59 ||
          (hours == 24 && minutes != 0)) {
        return (value: null, error: 'Enter a duration from 0 to 24 hours.');
      }
      return (value: hours * 60 + minutes, error: null);
    }
    if (text.isEmpty) return (value: null, error: null);
    if (kind == TrackerKind.text) return (value: text, error: null);
    final integer =
        kind == TrackerKind.counter || tracker.unit == TrackerUnit.count;
    final value = integer
        ? int.tryParse(text)
        : double.tryParse(text.replaceAll(',', '.'));
    if (value == null || !kind.accepts(value, tracker.unit)) {
      return (
        value: null,
        error: integer
            ? 'Enter a whole number of 0 or more.'
            : 'Enter a valid number.',
      );
    }
    return (value: value, error: null);
  }

  void _changed(String _) {
    _timer?.cancel();
    setState(() {
      _dirty = true;
      _error = null;
    });
    _timer = Timer(const Duration(milliseconds: 350), _flush);
  }

  bool _flush({bool showError = true}) {
    _timer?.cancel();
    if (!_dirty) return true;
    final parsed = _parse();
    if (parsed.error != null) {
      if (showError) setState(() => _error = parsed.error);
      return false;
    }
    if (showError) {
      setState(() {
        _dirty = false;
        _error = null;
      });
    } else {
      _dirty = false;
    }
    _submitted = parsed.value;
    widget.onSave(parsed.value);
    return true;
  }

  void _replace(Object? value) {
    _timer?.cancel();
    setState(() {
      _dirty = false;
      _error = null;
      _sliding = null;
      _submitted = value;
      _writeFields(value);
    });
    widget.onSave(value);
  }

  void _adjust(int delta) {
    if (_flush()) widget.onAdjust(delta);
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    final control = switch (kind) {
      TrackerKind.boolean || TrackerKind.daily || TrackerKind.weekly => Row(
        children: [
          Checkbox(
            semanticLabel: kind.habit
                ? 'Complete ${tracker.title}'
                : 'Mark ${tracker.title} yes or no',
            value: value == true,
            onChanged: (_) => widget.onToggle(),
          ),
          Flexible(child: Text(trackerValue(context, tracker, value))),
        ],
      ),
      TrackerKind.numeric => _field(
        _primary,
        'Value',
        keyboard: const TextInputType.numberWithOptions(
          decimal: true,
          signed: true,
        ),
        unit: tracker.unit.label,
      ),
      TrackerKind.counter || TrackerKind.limit => _counter(value as num?),
      TrackerKind.duration => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _slider(value as int?, min: 0, max: 1440, divisions: 96),
          Row(
            children: [
              Expanded(child: _field(_primary, 'Hours', hint: '–')),
              const SizedBox(width: 8),
              Expanded(child: _field(_minutes, 'Minutes', hint: '–')),
            ],
          ),
        ],
      ),
      TrackerKind.rating => _slider(
        value as int?,
        min: 1,
        max: 10,
        divisions: 9,
      ),
      TrackerKind.time => Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () async {
            final time = await showTimePicker(
              context: context,
              initialTime: value is int ? timeOfDay(value) : TimeOfDay.now(),
            );
            if (mounted && time != null) _replace(time.hour * 60 + time.minute);
          },
          icon: const Icon(Icons.schedule),
          label: Text(
            value == null
                ? 'Set time · No entry'
                : trackerValue(context, tracker, value),
          ),
        ),
      ),
      TrackerKind.text => _field(
        _primary,
        'Text',
        keyboard: TextInputType.multiline,
        multiline: true,
      ),
    };
    return Focus(
      onFocusChange: (focused) {
        _focused = focused;
        if (!focused) _flush();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: control),
              if (!kind.checkable)
                PopupMenuButton<String>(
                  tooltip: 'Value actions for ${tracker.title}',
                  onSelected: (_) => _replace(null),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      enabled: value != null || _dirty,
                      value: 'clear',
                      child: const Text('Clear value'),
                    ),
                  ],
                ),
            ],
          ),
          if (_error case final String error)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    );
  }

  Widget _counter(num? value) {
    final limit = widget.limit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Decrease ${tracker.title}',
              onPressed: () => _adjust(-1),
              icon: const Icon(Icons.remove),
            ),
            Expanded(
              child: _field(
                _primary,
                'Count',
                keyboard: TextInputType.numberWithOptions(
                  decimal: tracker.unit != TrackerUnit.count,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Increase ${tracker.title}',
              onPressed: () => _adjust(1),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        if (limit != null)
          Text(
            'Limit ${_number(limit)} ${tracker.unit.label}'
            '${value != null && value > limit ? ' · Over limit' : ''}',
            style: const TextStyle(color: secondary),
          ),
      ],
    );
  }

  Widget _slider(
    int? value, {
    required int min,
    required int max,
    required int divisions,
  }) {
    final draft = _dirty ? _parse().value as int? : value;
    final selected = _sliding?.round() ?? draft;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            label: tracker.title,
            child: Slider(
              min: min.toDouble(),
              max: max.toDouble(),
              divisions: divisions,
              value: (selected ?? (kind == TrackerKind.rating ? 5 : 0))
                  .toDouble(),
              label: selected == null
                  ? null
                  : trackerValue(context, tracker, selected),
              semanticFormatterCallback: (value) =>
                  trackerValue(context, tracker, value.round()),
              onChanged: (value) => setState(() => _sliding = value),
              onChangeEnd: (value) => _replace(value.round()),
            ),
          ),
        ),
        Flexible(child: Text(trackerValue(context, tracker, selected))),
      ],
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    TextInputType keyboard = TextInputType.number,
    String unit = '',
    String hint = 'No entry',
    bool multiline = false,
  }) => Semantics(
    label: '${tracker.title} $label',
    child: TextField(
      controller: controller,
      keyboardType: keyboard,
      minLines: 1,
      maxLines: multiline ? 3 : 1,
      decoration: InputDecoration(
        labelText: unit.isEmpty ? label : '$label ($unit)',
        hintText: hint,
      ),
      onChanged: kind == TrackerKind.text ? null : _changed,
      onSubmitted: (_) => _flush(),
    ),
  );
}

String _number(num value) =>
    value is double && value.abs() < 1e15 && value == value.roundToDouble()
    ? value.round().toString()
    : value.toString();

String trackerValue(BuildContext context, Tracker tracker, Object? value) {
  if (value == null && tracker.kind.checkable) value = false;
  if (value == null) return 'No entry';
  if (value is bool) {
    return tracker.kind.habit
        ? (value ? 'Done' : 'Not done')
        : (value ? 'Yes' : 'No');
  }
  if (tracker.kind == TrackerKind.time) {
    return timeOfDay(value as int).format(context);
  }
  if (tracker.kind == TrackerKind.duration) {
    final minutes = value as int;
    return '${minutes ~/ 60}h ${minutes % 60}m';
  }
  if (value is num) {
    final unit = tracker.unit.label;
    return unit.isEmpty ? _number(value) : '${_number(value)} $unit';
  }
  return value.toString();
}
