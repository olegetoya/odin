import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show TextEditingController;

String twoDigits(int value) => value.toString().padLeft(2, '0');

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
