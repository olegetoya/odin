import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';
import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../calendar/range_picker.dart';
import 'task_series.dart';

enum _End {
  never('Never'),
  date('On selected date'),
  count('After N occurrences');

  const _End(this.label);
  final String label;
}

Future<({RepeatRule? rule})?> pickRepeatRule(
  BuildContext context,
  DateTime first, {
  RepeatRule? initial,
}) => showDialog<({RepeatRule? rule})>(
  context: context,
  builder: (context) => SimpleDialog(
    title: const Text('Repeat task'),
    children: [
      SimpleDialogOption(
        onPressed: () => Navigator.pop(context, (rule: null)),
        child: const Text('Never'),
      ),
      for (final pattern in RepeatPattern.values)
        SimpleDialogOption(
          onPressed: () async {
            final rule = await showDialog<RepeatRule>(
              context: context,
              builder: (context) => _RepeatEditor(
                pattern,
                first,
                initial?.pattern == pattern ? initial : null,
              ),
            );
            if (context.mounted && rule != null) {
              Navigator.pop(context, (rule: rule));
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Text(pattern.label),
          ),
        ),
    ],
  ),
);

class _RepeatEditor extends StatefulWidget {
  const _RepeatEditor(this.pattern, this.first, this.initial);
  final RepeatPattern pattern;
  final DateTime first;
  final RepeatRule? initial;

  @override
  State<_RepeatEditor> createState() => _RepeatEditorState();
}

class _RepeatEditorState extends State<_RepeatEditor> {
  late DateTime start = widget.initial?.start ?? widget.first;
  late DateTime end = widget.initial?.end ?? localDay(start, 6);
  late DateTime month = DateTime(start.year, start.month);
  late _End ending =
      widget.pattern == RepeatPattern.range || widget.initial?.end != null
      ? _End.date
      : widget.initial?.count != null
      ? _End.count
      : _End.never;
  late int mask = widget.initial?.pattern == RepeatPattern.weekly
      ? widget.initial!.weekdays
      : 1 << (start.weekday - 1);
  late int interval = widget.initial?.interval ?? 2;
  late int active = widget.initial?.active ?? 2;
  late int off = widget.initial?.off ?? 2;
  late int count = widget.initial?.count ?? 7;
  DateTime? selectionAnchor;
  final cells = <DateTime, GlobalKey>{};

  void selectRange(DateTime first, DateTime last, bool pending) => setState(() {
    final range = orderedDays(first, last);
    start = range.start;
    end = range.end;
    selectionAnchor = pending ? first : null;
  });

  void selectDate(DateTime day) {
    final anchor = selectionAnchor;
    if (anchor != null || HardwareKeyboard.instance.isShiftPressed) {
      selectRange(anchor ?? start, day, false);
    } else {
      selectRange(day, day, true);
    }
  }

  RepeatRule get rule => RepeatRule(
    widget.pattern,
    start,
    end: ending == _End.date ? end : null,
    count: ending == _End.count ? count : null,
    weekdays: mask,
    interval: interval,
    active: active,
    off: off,
  );

  Widget number(String label, int current, ValueChanged<int> update) =>
      TextFormField(
        initialValue: current.toString(),
        keyboardType: TextInputType.number,
        decoration: InputDecoration(labelText: label),
        onChanged: (value) => setState(() => update(int.tryParse(value) ?? 0)),
      );

  Future<void> _date(bool first) async {
    final day = await pickDay(
      context,
      first ? start : end,
      first ? 'Starts' : 'Ends',
    );
    if (!mounted || day == null) return;
    setState(() {
      selectionAnchor = null;
      if (first) {
        start = day;
        month = DateTime(day.year, day.month);
      } else {
        end = day;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = rule;
    final valid =
        selected.valid &&
        (!selected.bounded || selected.total != null && selected.total! > 0);
    final dates = MaterialLocalizations.of(context);
    final rangePattern = widget.pattern == RepeatPattern.range;
    cells.removeWhere(
      (day, _) => day.year != month.year || day.month != month.month,
    );
    return AlertDialog(
      title: Text(widget.pattern.label),
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.pattern == RepeatPattern.weekly)
              Wrap(
                spacing: 5,
                runSpacing: 4,
                children: [
                  for (final (index, label) in weekdayNames.indexed)
                    FilterChip(
                      label: Text(label),
                      selected: mask & (1 << index) != 0,
                      onSelected: (_) => setState(() => mask ^= 1 << index),
                    ),
                ],
              ),
            if (widget.pattern == RepeatPattern.interval)
              number('Interval in days', interval, (value) => interval = value),
            if (widget.pattern == RepeatPattern.cycle) ...[
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: number(
                      'Active days',
                      active,
                      (value) => active = value,
                    ),
                  ),
                  Expanded(
                    child: number('Days off', off, (value) => off = value),
                  ),
                ],
              ),
              Text(
                'This task is absent on days off.',
                style: TextStyle(color: context.odin.secondary),
              ),
            ],
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Starts'),
              subtitle: Text(dates.formatCompactDate(start)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _date(true),
            ),
            if (widget.pattern != RepeatPattern.range)
              DropdownButtonFormField<_End>(
                initialValue: ending,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Ends'),
                items: [
                  for (final item in _End.values)
                    DropdownMenuItem(value: item, child: Text(item.label)),
                ],
                onChanged: (value) => setState(() => ending = value!),
              ),
            if (ending == _End.date)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('End date'),
                subtitle: Text(dates.formatCompactDate(end)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _date(false),
              ),
            if (ending == _End.count)
              number('Occurrences', count, (value) => count = value),
            if (!valid)
              const Text(
                'Select a valid schedule with at least one occurrence.',
              ),
            if (valid || rangePattern) ...[
              const Text('Schedule preview'),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Previous preview month',
                    icon: const Icon(Icons.chevron_left),
                    onPressed: month.year == 1 && month.month == 1
                        ? null
                        : () => setState(
                            () => month = DateTime(month.year, month.month - 1),
                          ),
                  ),
                  Expanded(
                    child: Text(
                      dates.formatMonthYear(month),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next preview month',
                    icon: const Icon(Icons.chevron_right),
                    onPressed: month.year == 9999 && month.month == 12
                        ? null
                        : () => setState(
                            () => month = DateTime(month.year, month.month + 1),
                          ),
                  ),
                ],
              ),
              if (rangePattern)
                RangeGestureRegion(
                  cells: cells,
                  select: selectRange,
                  child: _PreviewMonth(
                    month,
                    selected,
                    cells: cells,
                    onSelect: selectDate,
                  ),
                )
              else
                _PreviewMonth(month, selected),
              Text(
                '${selected.label}${selected.total == null ? '' : ' \u00b7 ${selected.total} scheduled'}',
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: valid ? () => Navigator.pop(context, selected) : null,
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _PreviewMonth extends StatelessWidget {
  const _PreviewMonth(this.month, this.rule, {this.cells, this.onSelect});
  final DateTime month;
  final RepeatRule rule;
  final Map<DateTime, GlobalKey>? cells;
  final ValueChanged<DateTime>? onSelect;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final first = month.weekday - 1;
    final length = DateUtils.getDaysInMonth(month.year, month.month);
    return Table(
      children: [
        TableRow(
          children: [
            for (final name in weekdayNames)
              Center(
                child: Text(
                  name[0],
                  style: TextStyle(color: context.odin.secondary),
                ),
              ),
          ],
        ),
        for (var week = 0; week < (first + length + 6) ~/ 7; week++)
          TableRow(
            children: [
              for (var col = 0; col < 7; col++)
                Builder(
                  builder: (context) {
                    final day = week * 7 + col - first + 1;
                    if (day < 1 || day > length) {
                      return const SizedBox(height: 32);
                    }
                    final date = DateTime(month.year, month.month, day);
                    final selected = rule.occurs(date);
                    final endpoint =
                        onSelect != null &&
                        (date == rule.start || date == rule.end);
                    final cell = Semantics(
                      selected: selected,
                      child: Container(
                        key: cells?.putIfAbsent(date, GlobalKey.new),
                        alignment: Alignment.center,
                        height: 32,
                        margin: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          color: endpoint
                              ? accent
                              : selected
                              ? accent.withValues(alpha: .18)
                              : null,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '$day',
                              style: TextStyle(
                                color: endpoint
                                    ? Theme.of(context).colorScheme.onPrimary
                                    : selected
                                    ? accent
                                    : null,
                              ),
                            ),
                            if (onSelect == null)
                              SizedBox(
                                height: 5,
                                child: selected
                                    ? Icon(Icons.circle, size: 4, color: accent)
                                    : null,
                              ),
                          ],
                        ),
                      ),
                    );
                    return onSelect == null
                        ? cell
                        : InkWell(onTap: () => onSelect!(date), child: cell);
                  },
                ),
            ],
          ),
      ],
    );
  }
}
