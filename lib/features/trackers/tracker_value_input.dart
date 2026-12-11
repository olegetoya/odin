import 'dart:async';
import 'dart:ui' show SemanticsValidationResult;

import 'package:material_ui/material_ui.dart';

import '../../app/digital_input.dart';
import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../app/time_editor.dart';
import '../tasks/task_dialogs.dart';
import 'tracker.dart';

typedef TrackerValueLayout = Widget Function(
  Widget value,
  Widget? progress,
  Widget? error,
);

const trackerStepButtonSize = 44.0;
const _limitGap = 4.0;
const _stepFieldPadding = 5.0;

double _stepTextWidth(BuildContext context, String text) =>
    TextPainter.computeWidth(
      text: TextSpan(text: text, style: Theme.of(context).textTheme.bodyLarge),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
    );

double minimumStepperWidth(
  BuildContext context,
  Tracker tracker,
  num? value,
  num? limit,
) {
  final reserve = _stepTextWidth(
    context,
    limit == null || tracker.unit == TrackerUnit.count ? '00' : '0.0',
  );
  final current = _stepTextWidth(
    context,
    value == null ? '\u2014' : _number(value),
  );
  final editable = current.clamp(reserve, double.infinity) + 4;
  return 2 * trackerStepButtonSize +
      2 * _stepFieldPadding +
      editable +
      (limit == null
          ? 0
          : _stepTextWidth(context, '/${_limitLabel(tracker, limit)}') +
                2 * _limitGap +
                2);
}

/// Edits a single tracker value. The caller owns persistence and the day.
class TrackerValueInput extends StatefulWidget {
  const TrackerValueInput({
    required this.tracker,
    required this.value,
    required this.onSave,
    required this.onAdjust,
    required this.onToggle,
    this.limit,
    this.layout,
    super.key,
  });

  final Tracker tracker;
  final Object? value;
  final num? limit;
  final ValueChanged<Object?> onSave;
  final TrackerValueLayout? layout;

  /// Applies a relative step to the latest stored value.
  final ValueChanged<int> onAdjust;
  final VoidCallback onToggle;

  @override
  State<TrackerValueInput> createState() => _TrackerValueInputState();
}

class _TrackerValueInputState extends State<TrackerValueInput> {
  final _primary = TextEditingController();
  Timer? _timer;
  bool _dirty = false;
  bool _focused = false;
  String? _error;
  double? _sliding;
  Object? _submitted;
  bool _invalidDuration = false;
  int? _duration;
  late final _durationInput = DigitalInput(
    bounds: const [(min: 0, max: 24), (min: 0, max: 59)],
    allowUnset: true,
    accepts: (values) => values.first < 24 || values.last == 0,
    onEdit: (values, {required rejected}) {
      if (rejected) {
        setState(() => _invalidDuration = true);
        return;
      }
      final previous = _duration;
      _duration = values == null ? null : values.first * 60 + values.last;
      if (_invalidDuration) setState(() => _invalidDuration = false);
      if (previous != _duration || _dirty) {
        _changed(values == null ? '' : 'duration');
      }
    },
  );

  Tracker get tracker => widget.tracker;
  TrackerKind get kind => tracker.kind;

  @override
  void initState() {
    super.initState();
    _writeFields(widget.value);
  }

  bool get _composing => !_primary.value.composing.isCollapsed;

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
    super.dispose();
  }

  void _writeFields(Object? value) {
    if (kind == TrackerKind.duration) {
      final minutes = _duration = value as int?;
      _invalidDuration = false;
      _durationInput.write(
        _primary,
        minutes == null ? null : [minutes ~/ 60, minutes % 60],
      );
    } else {
      final text = value is num ? _number(value) : value?.toString() ?? '';
      _primary.text = text;
    }
  }

  ({Object? value, String? error}) _parse() {
    final text = _primary.text.trim();
    if (kind == TrackerKind.duration) return (value: _duration, error: null);
    if (text.isEmpty) return (value: null, error: null);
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

  void _changed(String text) {
    _timer?.cancel();
    setState(() {
      _dirty = true;
      _error = null;
    });
    if (text.trim().isNotEmpty) {
      _timer = Timer(const Duration(milliseconds: 350), _flush);
    }
  }

  bool _flush({bool showError = true}) {
    _timer?.cancel();
    if (!_dirty) return true;
    if (_composing) return false;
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
    final selected =
        _sliding?.round() ??
        (kind == TrackerKind.duration && _dirty ? _duration : value);
    final control = switch (kind) {
      TrackerKind.daily || TrackerKind.weekly => Checkbox(
        semanticLabel: 'Complete ${tracker.title}',
        value: value == true,
        onChanged: (_) => widget.onToggle(),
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
      TrackerKind.duration => _field(
        _primary,
        'Duration (hours and minutes)',
        hint: 'hh:mm',
        keyboard: TextInputType.datetime,
      ),
      TrackerKind.rating => TextButton(
        style: TextButton.styleFrom(padding: EdgeInsets.zero),
        onPressed: () => _editRating(value as int?),
        child: Text(selected == null ? '\u2014' : '$selected / 10'),
      ),
      TrackerKind.time => Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => _editTime(value as int?),
          child: Text(
            value == null ? 'Set time' : trackerValue(context, tracker, value),
          ),
        ),
      ),
    };
    final progress = switch (kind) {
      TrackerKind.duration => _slider(
        selected as int?,
        min: 0,
        max: 1440,
        divisions: 96,
      ),
      TrackerKind.rating => _slider(
        selected as int?,
        min: 1,
        max: 10,
        divisions: 9,
      ),
      _ => null,
    };
    final error = switch (_error) {
      final String message => Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
      null => null,
    };
    final editableValue = Focus(
      onFocusChange: (focused) {
        if (mounted) {
          setState(() {
            _focused = focused;
            if (!focused) _invalidDuration = false;
          });
        }
        if (!focused) {
          _flush();
        }
      },
      child: control,
    );
    return widget.layout?.call(editableValue, progress, error) ??
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [editableValue, ?progress, ?error],
        );
  }

  Future<void> _editRating(int? value) async {
    var rating = value ?? 5;
    final result = await showDialog<({int? value})>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Edit rating'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${tracker.title}  \u00b7  $rating / 10'),
              Slider(
                value: rating.toDouble(),
                min: 1,
                max: 10,
                divisions: 9,
                label: '$rating / 10',
                onChanged: (next) => update(() => rating = next.round()),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, (value: null)),
                child: const Text('Reset'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, (value: rating)),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (mounted && result != null) _replace(result.value);
  }

  Future<void> _editTime(int? value) async {
    final result = await editOdinTime(
      context,
      value == null ? TimeOfDay.now() : timeOfDay(value),
      reset: true,
    );
    if (!mounted || result == null) return;
    final time = result.time;
    _replace(time == null ? null : time.hour * 60 + time.minute);
  }

  Widget _counter(num? value) {
    final limit = widget.limit;
    final attempted = _dirty ? _parse().value : value;
    final over = limit != null && attempted is num && attempted > limit;
    final style = IconButton.styleFrom(
      fixedSize: const Size.square(trackerStepButtonSize),
      minimumSize: const Size.square(trackerStepButtonSize),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
    );
    return Row(
      children: [
        IconButton(
          tooltip: 'Decrease ${tracker.title}',
          style: style,
          onPressed: () => _adjust(-1),
          icon: const Icon(Icons.remove, size: 18),
        ),
        Expanded(
          child: limit != null
              ? _limitField(limit, over)
              : _field(
                  _primary,
                  'Count',
                  hint: '—',
                  alignment: TextAlign.center,
                  keyboard: TextInputType.numberWithOptions(
                    decimal: tracker.unit != TrackerUnit.count,
                  ),
                ),
        ),
        IconButton(
          tooltip: 'Increase ${tracker.title}',
          style: style,
          onPressed: () => _adjust(1),
          icon: const Icon(Icons.add, size: 18),
        ),
      ],
    );
  }

  Widget _limitField(num limit, bool over) {
    final theme = Theme.of(context);
    final warning = theme.colorScheme.error;
    final style = theme.textTheme.bodyLarge!;
    final denominator = _limitLabel(tracker, limit);
    final digits = _primary.text.isEmpty ? '—' : _primary.text;
    final currentWidth = (_stepTextWidth(context, digits) + 3).clamp(
      15.0,
      double.infinity,
    );
    final goalWidth = _stepTextWidth(context, denominator) + 1;
    final goal = Text(
      denominator,
      style: style.copyWith(color: secondary),
      maxLines: 1,
      overflow: OdinLayout.windows
          ? TextOverflow.ellipsis
          : TextOverflow.visible,
    );
    final separator = Text('/', style: style.copyWith(color: secondary));
    return InputDecorator(
      isFocused: _focused,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: _stepFieldPadding,
          vertical: 9,
        ),
        enabledBorder: over
            ? OutlineInputBorder(borderSide: BorderSide(color: warning))
            : null,
        focusedBorder: over
            ? OutlineInputBorder(
                borderSide: BorderSide(color: warning, width: 2),
              )
            : null,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        spacing: _limitGap,
        children: [
          Flexible(
            flex: currentWidth.ceil(),
            child: SizedBox(
              width: currentWidth,
              child: Semantics(
                label:
                    '${tracker.title}, limit $denominator${over ? ', over limit' : ''}',
                child: TextField(
                  controller: _primary,
                  style: over ? style.copyWith(color: warning) : style,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.numberWithOptions(
                    decimal: tracker.unit != TrackerUnit.count,
                  ),
                  decoration: const InputDecoration.collapsed(
                    hintText: '\u2014',
                    border: InputBorder.none,
                  ),
                  onChanged: _changed,
                  onSubmitted: (_) => _flush(),
                ),
              ),
            ),
          ),
          separator,
          Flexible(
            flex: goalWidth.ceil(),
            child: SizedBox(
              width: goalWidth,
              child: Tooltip(
                message: denominator,
                child: OdinLayout.windows
                    ? goal
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: goal,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _slider(
    int? value, {
    required int min,
    required int max,
    required int divisions,
  }) {
    final theme = Theme.of(context);
    final draft = _dirty ? _parse().value as int? : value;
    return SliderTheme(
      data: theme.sliderTheme.copyWith(
        trackHeight: progressThickness,
        trackShape: const OdinSliderTrackShape(),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        tickMarkShape: SliderTickMarkShape.noTickMark,
        inactiveTrackColor: progressTrack,
        activeTrackColor: theme.colorScheme.primary,
      ),
      child: Semantics(
        label: tracker.title,
        value: draft == null ? 'No entry' : null,
        child: Slider(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: divisions,
          value: (draft ?? min).toDouble(),
          semanticFormatterCallback: (value) =>
              trackerValue(context, tracker, value.round()),
          onChanged: (value) => setState(() {
            _timer?.cancel();
            _dirty = false;
            _error = null;
            _sliding = value;
            if (kind == TrackerKind.duration) _writeFields(value.round());
          }),
          onChangeEnd: (value) => _replace(value.round()),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    TextInputType keyboard = TextInputType.number,
    String unit = '',
    String hint = 'No entry',
    TextAlign alignment = TextAlign.start,
  }) {
    final trailing = unit.isEmpty ? null : unit;
    final duration = kind == TrackerKind.duration;
    final warning = Theme.of(context).colorScheme.error;
    return Semantics(
      label: '${tracker.title} $label',
      validationResult: _invalidDuration
          ? SemanticsValidationResult.invalid
          : SemanticsValidationResult.none,
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        inputFormatters: duration ? [_durationInput] : null,
        minLines: 1,
        maxLines: 1,
        textAlign: alignment,
        decoration: InputDecoration(
          hintText: hint,
          enabledBorder: _invalidDuration
              ? OutlineInputBorder(borderSide: BorderSide(color: warning))
              : null,
          focusedBorder: _invalidDuration
              ? OutlineInputBorder(
                  borderSide: BorderSide(color: warning, width: 2),
                )
              : null,
          suffixIconConstraints: const BoxConstraints(),
          suffixIcon: trailing == null
              ? null
              : Padding(
                  padding: const EdgeInsetsDirectional.only(end: 7),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 48),
                    child: Tooltip(
                      message: trailing,
                      child: Text(
                        trailing,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: secondary),
                      ),
                    ),
                  ),
                ),
          isDense: true,
          contentPadding: EdgeInsets.symmetric(
            horizontal: kind == TrackerKind.counter ? _stepFieldPadding : 8,
            vertical: 10,
          ),
        ),
        onChanged: duration ? null : _changed,
        onSubmitted: (_) => _flush(),
      ),
    );
  }
}

String _number(num value) =>
    value is double && value.abs() < 1e15 && value == value.roundToDouble()
    ? value.round().toString()
    : value.toString();

String _limitLabel(Tracker tracker, num limit) => [
  _number(limit),
  if (tracker.unit != TrackerUnit.count && tracker.unit.label.isNotEmpty)
    tracker.unit.label,
].join(' ');

String trackerValue(
  BuildContext context,
  Tracker tracker,
  Object? value, {
  num? limit,
}) {
  if (limit != null) {
    final current = value is num ? _number(value) : '—';
    return '$current / ${_limitLabel(tracker, limit)}';
  }
  if (value == null && tracker.kind.checkable) value = false;
  if (value == null) return 'No entry';
  if (value is bool) return value ? 'Done' : 'Not done';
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
