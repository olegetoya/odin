import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const digitalInputStyle = TextStyle(
  fontSize: 28,
  fontFeatures: [FontFeature.tabularFigures()],
  letterSpacing: 4,
);

String twoDigits(int value) => value.toString().padLeft(2, '0');

enum HourMinuteRange {
  clock24(0, 23),
  clock12(1, 12),
  duration(0, 24);

  const HourMinuteRange(this.firstHour, this.lastHour);
  final int firstHour, lastHour;
}

/// One fixed mask. Empty positions remain visible and cannot become a value.
class HourMinuteInput extends TextInputFormatter {
  HourMinuteInput(this.range, this.onEdit);

  final HourMinuteRange range;
  final void Function(int? minutes, {required bool rejected}) onEdit;
  static const blank = FixedDigitInput.blank;
  static const empty = '––:––';
  static const _positions = [0, 1, 3, 4];
  static final _paste = RegExp(r'^\d\d:?\d\d$');
  static final _digits = RegExp(r'^\d+$');
  bool replaceFromStart = true;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue old,
    TextEditingValue next,
  ) {
    if (!next.composing.isCollapsed) return old;
    final oldText = old.text;
    final text = next.text;
    if (text == oldText && old.selection == next.selection) return next;
    final selection = old.selection;
    final edit = FixedDigitInput.edit(old, next);
    final inserted = text.substring(edit.start, edit.insertEnd);
    TextEditingValue reject() {
      onEdit(null, rejected: true);
      return old;
    }

    final characters = oldText.split('');
    var index = _positions.where((position) => position < edit.start).length;
    if (_paste.hasMatch(inserted)) {
      final digits = inserted.replaceAll(':', '');
      for (final (i, position) in _positions.indexed) {
        characters[position] = digits[i];
      }
      index = 4;
    } else {
      if (inserted.isNotEmpty && !_digits.hasMatch(inserted)) return reject();
      if (index + inserted.length > 4) return reject();
      if (inserted.isNotEmpty &&
          replaceFromStart &&
          index == 0 &&
          selection.isCollapsed) {
        for (final position in _positions) {
          characters[position] = blank;
        }
      }
      for (final position in _positions) {
        if (position >= edit.start && position < edit.end) {
          characters[position] = blank;
        }
      }
      if (inserted.isEmpty && oldText.substring(edit.start, edit.end) == ':') {
        if (selection.extentOffset > edit.start) {
          characters[1] = blank;
          index = 1;
        } else {
          characters[3] = blank;
        }
      }
      for (final digit in inserted.split('')) {
        characters[_positions[index++]] = digit;
      }
    }

    bool matches(int number, int position) {
      final digits = twoDigits(number);
      return (characters[position] == blank ||
              characters[position] == digits[0]) &&
          (characters[position + 1] == blank ||
              characters[position + 1] == digits[1]);
    }

    final validMinute = Iterable<int>.generate(60).any((m) => matches(m, 3));
    final possible = Iterable<int>.generate(
      range.lastHour - range.firstHour + 1,
      (i) => i + range.firstHour,
    ).any((h) => matches(h, 0) && (h == 24 ? matches(0, 3) : validMinute));
    if (!possible && inserted.isNotEmpty) return reject();
    replaceFromStart = false;
    final display = characters.join();
    onEdit(
      display.contains(blank)
          ? null
          : int.parse(display.substring(0, 2)) * 60 +
                int.parse(display.substring(3)),
      rejected: false,
    );
    return TextEditingValue(
      text: display,
      selection: TextSelection.collapsed(
        offset: index == 4 ? 5 : _positions[index],
      ),
    );
  }
}

/// Numeric segments keep their typed digits independently of their display
/// padding. The same mapping works with a single field or a colon separator.
class DigitalInput extends TextInputFormatter {
  DigitalInput({
    required this.bounds,
    required this.onEdit,
    this.allowUnset = false,
    this.accepts,
  });

  final List<({int min, int max})> bounds;
  final void Function(List<int>? values, {required bool rejected}) onEdit;
  final bool allowUnset;
  final bool Function(List<int>)? accepts;
  static final _digits = RegExp(r'^[0-9]{0,2}$');

  List<String> _logical = [];
  String _display = '';

  void write(
    TextEditingController controller,
    List<int>? values, {
    bool emptyDraft = false,
  }) {
    _display = values?.map(twoDigits).join(':') ?? '';
    _logical = emptyDraft
        ? List.filled(bounds.length, '')
        : (_display.isEmpty ? [] : _display.split(':'));
    final selection = controller.selection;
    controller.value = TextEditingValue(
      text: _display,
      selection: selection.isValid
          ? TextSelection(
              baseOffset: math.min(selection.baseOffset, _display.length),
              extentOffset: math.min(selection.extentOffset, _display.length),
            )
          : TextSelection.collapsed(offset: _display.length),
    );
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final old = oldValue.text;
    final next = newValue.text;
    if (old != _display) {
      _logical = old.isEmpty ? [] : old.split(':');
      _display = old;
    }
    final selection = oldValue.selection;
    final caret = newValue.selection.extentOffset;
    final replacement =
        selection.isValid &&
        !selection.isCollapsed &&
        newValue.selection.isCollapsed &&
        _matches(old, next, selection.start, selection.end, caret);
    if (old == next && !replacement) {
      if (!oldValue.composing.isCollapsed && newValue.composing.isCollapsed) {
        final values = [
          for (final (index, digits) in _logical.indexed)
            int.tryParse(digits) ?? bounds[index].min,
        ];
        onEdit(values.isEmpty ? null : values, rejected: false);
      }
      return newValue;
    }

    TextEditingValue reject() {
      onEdit(null, rejected: true);
      return oldValue.copyWith(composing: TextRange.empty);
    }

    if (next.isEmpty && allowUnset) {
      _logical = [];
      _display = '';
      onEdit(null, rejected: false);
      return const TextEditingValue(
        selection: TextSelection.collapsed(offset: 0),
      );
    }

    final edit = replacement
        ? (start: selection.start, end: selection.end, insertEnd: caret)
        : _difference(old, next, selection, caret);
    final inserted = next.substring(edit.start, edit.insertEnd);
    if (inserted.isEmpty && old.substring(edit.start, edit.end) == ':') {
      final offset =
          selection.isCollapsed && selection.extentOffset == edit.start
          ? edit.end
          : edit.start;
      onEdit([
        for (final (index, digits) in _logical.indexed)
          int.tryParse(digits) ?? bounds[index].min,
      ], rejected: false);
      return oldValue.copyWith(
        selection: TextSelection.collapsed(offset: offset),
        composing: TextRange.empty,
      );
    }
    final parts = _logical.isEmpty
        ? List.filled(bounds.length, '')
        : [..._logical];
    final first = math.min(edit.start ~/ 3, bounds.length - 1);
    final last = math.min(edit.end ~/ 3, bounds.length - 1);
    final firstStart = _offset(parts[first], edit.start - first * 3);
    final lastEnd = _offset(parts[last], edit.end - last * 3);
    final insertedParts = inserted.split(':');
    var to = first;
    var logicalCaret = 0;
    if (insertedParts.length > 1) {
      to = first + insertedParts.length - 1;
      if (to >= bounds.length) return reject();
      logicalCaret = insertedParts.last.length;
      insertedParts[0] =
          parts[first].substring(0, firstStart) + insertedParts[0];
      if (to == last) {
        insertedParts[insertedParts.length - 1] += parts[last].substring(
          lastEnd,
        );
      }
      parts.setRange(first, to + 1, insertedParts);
    } else {
      final left = parts[first].substring(0, firstStart);
      logicalCaret = left.length + inserted.length;
      parts[first] =
          left +
          inserted +
          (first == last ? parts[last].substring(lastEnd) : '');
      for (var index = first + 1; index <= last; index++) {
        parts[index] = index == last ? parts[last].substring(lastEnd) : '';
      }
    }

    final values = <int>[];
    for (var index = 0; index < parts.length; index++) {
      var digits = parts[index];
      if (!_digits.hasMatch(digits)) return reject();
      final range = bounds[index];
      if (digits == '0' && inserted.isEmpty && range.min == 1) {
        digits = parts[index] = '';
      }
      final value = int.tryParse(digits) ?? range.min;
      if (value < range.min || value > range.max) return reject();
      values.add(value);
    }
    if (accepts?.call(values) == false) return reject();
    _logical = parts;
    _display = values.map(twoDigits).join(':');
    final offset = to * 3 + 2 - parts[to].length + logicalCaret;
    onEdit(values, rejected: false);
    return TextEditingValue(
      text: _display,
      selection: TextSelection.collapsed(offset: offset),
      composing: _display == next && newValue.isComposingRangeValid
          ? newValue.composing
          : TextRange.empty,
    );
  }

  static int _offset(String digits, int offset) =>
      (offset - (2 - digits.length)).clamp(0, digits.length);

  static bool _matches(
    String old,
    String next,
    int start,
    int end,
    int caret,
  ) =>
      0 <= start &&
      start <= end &&
      end <= old.length &&
      start <= caret &&
      caret <= next.length &&
      old.substring(0, start) == next.substring(0, start) &&
      old.substring(end) == next.substring(caret);

  static ({int start, int end, int insertEnd}) _difference(
    String old,
    String next,
    TextSelection selection,
    int caret,
  ) {
    if (selection.isValid && selection.isCollapsed) {
      final previous = selection.extentOffset;
      final delta = next.length - old.length;
      if (delta < 0 && _matches(old, next, caret, caret - delta, caret)) {
        return (start: caret, end: caret - delta, insertEnd: caret);
      }
      if (_matches(old, next, previous, previous, caret)) {
        return (start: previous, end: previous, insertEnd: caret);
      }
    }

    var suffix = 0;
    final trailing = caret < 0 ? 0 : next.length - caret;
    while (suffix < trailing &&
        suffix < old.length &&
        next[next.length - 1 - suffix] == old[old.length - 1 - suffix]) {
      suffix++;
    }
    var start = 0;
    while (start < old.length - suffix &&
        start < next.length - suffix &&
        old[start] == next[start]) {
      start++;
    }
    return (
      start: start,
      end: old.length - suffix,
      insertEnd: next.length - suffix,
    );
  }
}

class DigitHighlight extends TextEditingController {
  DigitHighlight(this.isDigit);

  final bool Function(int) isDigit;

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
        !isDigit(offset)) {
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

/// Fixed-width numeric input with separators that cannot be overwritten.
class FixedDigitInput extends TextInputFormatter {
  FixedDigitInput(this.mask, this.acceptsPaste)
    : positions = [
        for (var i = 0; i < mask.length; i++)
          if (_slot.hasMatch(mask[i])) i,
      ];

  static const blank = '–';
  static final _slot = RegExp(r'[A-Z]');
  static final _digits = RegExp(r'^[0-9]+$');
  final String mask;
  final List<int> positions;
  final bool Function(String) acceptsPaste;

  static ({int start, int end, int insertEnd}) edit(
    TextEditingValue old,
    TextEditingValue next,
  ) {
    final selection = old.selection;
    final caret = next.selection.extentOffset;
    return DigitalInput._matches(
          old.text,
          next.text,
          selection.start,
          selection.end,
          caret,
        )
        ? (start: selection.start, end: selection.end, insertEnd: caret)
        : DigitalInput._difference(old.text, next.text, selection, caret);
  }

  String? _paste(String text) {
    if (text.length == positions.length && _digits.hasMatch(text)) {
      final result = mask.split('');
      for (final (i, position) in positions.indexed) {
        result[position] = text[i];
      }
      return result.join();
    }
    if (text.length == mask.length &&
        Iterable<int>.generate(mask.length).every(
          (i) => positions.contains(i)
              ? _digits.hasMatch(text[i])
              : text[i] == mask[i],
        )) {
      return text;
    }
    return null;
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue old,
    TextEditingValue next,
  ) {
    if (!next.composing.isCollapsed) return old;
    final change = edit(old, next);
    final inserted = next.text.substring(change.start, change.insertEnd);
    // Some input clients replace the field without reporting the selected range.
    if (inserted.contains(RegExp(r'[^0-9]')) &&
        next.text.length == mask.length) {
      final pasted = _paste(next.text);
      return pasted != null && acceptsPaste(pasted)
          ? next.copyWith(composing: TextRange.empty)
          : old;
    }
    if (inserted.length >= positions.length) {
      final pasted = _paste(inserted);
      if (pasted == null || !acceptsPaste(pasted)) return old;
      return TextEditingValue(
        text: pasted,
        selection: TextSelection.collapsed(offset: mask.length),
      );
    }
    if (inserted.isNotEmpty && !_digits.hasMatch(inserted)) return old;
    final characters = old.text.split('');
    var index = positions.where((position) => position < change.start).length;
    if (index + inserted.length > positions.length) return old;
    for (final position in positions) {
      if (position >= change.start && position < change.end) {
        characters[position] = blank;
      }
    }
    if (inserted.isEmpty &&
        old.selection.isCollapsed &&
        change.start < change.end &&
        !positions.contains(change.start)) {
      final backspace = old.selection.extentOffset > change.start;
      final target = backspace ? index - 1 : index;
      if (target >= 0 && target < positions.length) {
        characters[positions[target]] = blank;
        index = target;
      }
    }
    for (final digit in inserted.split('')) {
      characters[positions[index++]] = digit;
    }
    return TextEditingValue(
      text: characters.join(),
      selection: TextSelection.collapsed(
        offset: index == positions.length ? mask.length : positions[index],
      ),
    );
  }
}
