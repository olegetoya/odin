import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/day.dart';
import 'date_time.dart';
import 'digital_input.dart';
import 'obsidian.dart';

Future<DateTime?> pickDay(
  BuildContext context,
  DateTime initial,
  String title, {
  DateTime? exclude,
  DateTime? earliest,
  DateTime? shortcutsFrom,
  DateTime? latest,
  DateTime? todayShortcut,
  bool Function(DateTime)? selectable,
}) {
  final first = earliest == null ? DateTime(1) : localDay(earliest);
  final last = latest == null ? DateTime(9999, 12, 31) : localDay(latest);
  bool allowed(DateTime day) =>
      !day.isBefore(first) &&
      !day.isAfter(last) &&
      day != exclude &&
      (selectable?.call(day) ?? true);
  var selected = localDay(initial);
  if (!allowed(selected)) {
    final seed = selected.isAfter(last) ? last : first;
    selected = seed;
    while (!selected.isAfter(last) && !allowed(selected)) {
      selected = localDay(selected, 1);
    }
    if (!allowed(selected)) {
      selected = localDay(seed, -1);
      while (!selected.isBefore(first) && !allowed(selected)) {
        selected = localDay(selected, -1);
      }
    }
    if (!allowed(selected)) return Future.value(null);
  }
  var manual = false;
  var valid = true;
  String? draft;
  return showDialog<DateTime>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final l = MaterialLocalizations.of(context);
        void accept() {
          if (valid) Navigator.pop(context, selected);
        }

        final base = shortcutsFrom == null ? null : localDay(shortcutsFrom);
        return AlertDialog(
          scrollable: true,
          insetPadding: odinEditorInsets,
          title: Text(title),
          content: SizedBox(
            width: 360,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => update(() => manual = !manual),
                    icon: Icon(
                      manual ? Icons.calendar_today : Icons.edit_outlined,
                    ),
                    label: Text(manual ? 'Show calendar' : 'Enter date'),
                  ),
                ),
                if (base != null)
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (label, day) in [
                        ('Tomorrow', localDay(base, 1)),
                        ('Next Monday', localDay(weekStart(base), 7)),
                      ])
                        TextButton(
                          onPressed: allowed(day)
                              ? () => Navigator.pop(context, day)
                              : null,
                          child: Text(label),
                        ),
                    ],
                  ),
                if (manual)
                  _ManualDate(
                    initial: selected,
                    draft: draft,
                    allowed: allowed,
                    onChanged: (text, day) => update(() {
                      draft = text;
                      valid = day != null;
                      if (day != null) selected = day;
                    }),
                    onSubmitted: accept,
                  )
                else ...[
                  Text(l.formatFullDate(selected)),
                  CalendarDatePicker(
                    initialDate: selected,
                    firstDate: first,
                    lastDate: last,
                    selectableDayPredicate: allowed,
                    onDateChanged: (day) => update(() {
                      selected = day;
                      draft = null;
                      valid = true;
                    }),
                  ),
                ],
                if (todayShortcut != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: allowed(todayShortcut)
                          ? () => Navigator.pop(context, todayShortcut)
                          : null,
                      child: const Text('Go to today'),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: valid ? accept : null,
              child: const Text('OK'),
            ),
          ],
        );
      },
    ),
  );
}

class _ManualDate extends StatefulWidget {
  const _ManualDate({
    required this.initial,
    required this.draft,
    required this.allowed,
    required this.onChanged,
    required this.onSubmitted,
  });

  final DateTime initial;
  final String? draft;
  final bool Function(DateTime) allowed;
  final void Function(String, DateTime?) onChanged;
  final VoidCallback onSubmitted;

  @override
  State<_ManualDate> createState() => _ManualDateState();
}

class _ManualDateState extends State<_ManualDate> {
  late final OdinDateFormat _format;
  late final FixedDigitInput _input;
  late final DigitHighlight _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final l = MaterialLocalizations.of(context);
    final format = l is OdinDateLocalizations
        ? l.format
        : OdinDateFormat.monthFirst;
    _format = format == OdinDateFormat.monthName ? OdinDateFormat.dots : format;
    _input = FixedDigitInput(_format.label, (draft) => _parse(draft) != null);
    _controller = DigitHighlight(_input.positions.contains)
      ..value = TextEditingValue(
        text: widget.draft ?? _format.formatter.format(widget.initial),
        selection: const TextSelection.collapsed(offset: 0),
      );
    _controller.addListener(_skipSeparator);
  }

  void _skipSeparator() {
    final selection = _controller.selection;
    final offset = selection.extentOffset;
    if (selection.isCollapsed &&
        offset >= 0 &&
        offset < _format.label.length &&
        !_input.positions.contains(offset)) {
      _controller.selection = TextSelection.collapsed(offset: offset + 1);
    }
  }

  bool _initialized = false;

  DateTime? _parse(String text) {
    if (text.contains(FixedDigitInput.blank)) return null;
    final date = _format.formatter.tryParseStrict(text);
    return date != null &&
            date.year >= 1 &&
            date.year <= 9999 &&
            widget.allowed(date)
        ? date
        : null;
  }

  void _move(int direction) {
    final selection = _controller.selection;
    final offset = direction < 0 ? selection.start : selection.end;
    final positions = _input.positions;
    final target = !selection.isCollapsed
        ? offset
        : direction < 0
        ? positions.lastWhere((i) => i < offset, orElse: () => 0)
        : positions.firstWhere(
            (i) => i > offset,
            orElse: () => _format.label.length,
          );
    _controller.selection = TextSelection.collapsed(offset: target);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _controller.text;
    final partial = text.contains(FixedDigitInput.blank);
    final width = math.min(
      360.0,
      MediaQuery.sizeOf(context).width - odinEditorInsets.horizontal - 48,
    );
    final fontSize = math.min(28.0, math.max(16.0, (width - 44) / 8));
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _move(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _move(1),
      },
      child: TextField(
        key: const ValueKey('manual-date-input'),
        autofocus: true,
        selectAllOnFocus: false,
        keyboardType: TextInputType.number,
        controller: _controller,
        textAlign: TextAlign.center,
        style: digitalInputStyle.copyWith(fontSize: fontSize),
        decoration: InputDecoration(
          labelText: _format.label,
          helperText: partial ? 'Complete the date.' : null,
          errorText: !partial && _parse(text) == null
              ? 'Enter a valid date.'
              : null,
        ),
        inputFormatters: [_input],
        onChanged: (draft) => widget.onChanged(draft, _parse(draft)),
        onSubmitted: (_) => widget.onSubmitted(),
      ),
    );
  }
}
