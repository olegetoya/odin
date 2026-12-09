import 'package:material_ui/material_ui.dart';

import '../core/day.dart';

Future<DateTime?> pickDay(
  BuildContext context,
  DateTime initial,
  String title, {
  DateTime? exclude,
  DateTime? earliest,
  DateTime? shortcutsFrom,
}) {
  final first = earliest == null ? DateTime(1) : localDay(earliest);
  final last = DateTime(9999, 12, 31);
  bool allowed(DateTime day) =>
      !day.isBefore(first) && !day.isAfter(last) && day != exclude;
  var selected = localDay(initial);
  if (!allowed(selected)) {
    selected = selected.isAfter(last) ? last : first;
    if (selected == exclude) {
      selected = localDay(selected, selected == last ? -1 : 1);
    }
  }
  var manual = false;
  final form = GlobalKey<FormState>();
  return showDialog<DateTime>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final l = MaterialLocalizations.of(context);
        void accept() {
          if (!manual || form.currentState!.validate()) {
            form.currentState?.save();
            Navigator.pop(context, selected);
          }
        }

        final base = shortcutsFrom == null ? null : localDay(shortcutsFrom);
        return AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 16,
          ),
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
                    onPressed: () => update(() {
                      if (manual && form.currentState!.validate()) {
                        form.currentState!.save();
                      }
                      manual = !manual;
                    }),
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
                  Form(
                    key: form,
                    child: InputDatePickerFormField(
                      autofocus: true,
                      keyboardType: TextInputType.text,
                      initialDate: selected,
                      firstDate: first,
                      lastDate: last,
                      selectableDayPredicate: allowed,
                      onDateSaved: (day) => selected = day,
                      onDateSubmitted: (day) => Navigator.pop(context, day),
                    ),
                  )
                else ...[
                  Text(l.formatFullDate(selected)),
                  CalendarDatePicker(
                    initialDate: selected,
                    firstDate: first,
                    lastDate: last,
                    selectableDayPredicate: allowed,
                    onDateChanged: (day) => update(() => selected = day),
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
            FilledButton(onPressed: accept, child: const Text('OK')),
          ],
        );
      },
    ),
  );
}
