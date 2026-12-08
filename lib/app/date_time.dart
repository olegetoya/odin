import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'obsidian.dart';

enum OdinDateFormat {
  dots('DD.MM.YYYY', 'dd.MM.yyyy'),
  dayFirst('DD/MM/YYYY', 'dd/MM/yyyy'),
  monthFirst('MM/DD/YYYY', 'MM/dd/yyyy'),
  iso('YYYY-MM-DD', 'yyyy-MM-dd'),
  monthName('DD MMM YYYY', 'dd MMM yyyy');

  const OdinDateFormat(this.label, this.pattern);
  final String label;
  final String pattern;

  DateFormat get formatter => DateFormat(pattern, 'en_US');
}

class OdinDateLocalizations extends DefaultMaterialLocalizations {
  const OdinDateLocalizations(this.format);
  final OdinDateFormat format;

  @override
  String formatCompactDate(DateTime date) => format.formatter.format(date);

  @override
  String formatShortDate(DateTime date) => formatCompactDate(date);

  @override
  String formatMediumDate(DateTime date) => formatCompactDate(date);

  @override
  String formatFullDate(DateTime date) => formatCompactDate(date);

  @override
  int get firstDayOfWeekIndex => DateTime.monday;

  @override
  String get dateHelpText => format.label;

  @override
  DateTime? parseCompactDate(String? inputString) {
    final date = format.formatter.tryParseStrict(inputString?.trim() ?? '');
    return date != null && date.year >= 1 && date.year <= 9999 ? date : null;
  }
}

class OdinDateDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const OdinDateDelegate(this.format);
  final OdinDateFormat format;

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'en';

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture(OdinDateLocalizations(format));

  @override
  bool shouldReload(OdinDateDelegate old) => format != old.format;
}

class DateTimeSettings extends StatelessWidget {
  const DateTimeSettings(this.date, this.use24Hour, this.save, {super.key});
  final OdinDateFormat date;
  final bool use24Hour;
  final Future<void> Function(String, int) save;

  @override
  Widget build(BuildContext context) => Panel(
    'Date & Time',
    Column(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<OdinDateFormat>(
          key: ValueKey(date),
          initialValue: date,
          decoration: const InputDecoration(labelText: 'Date format'),
          items: [
            for (final item in OdinDateFormat.values)
              DropdownMenuItem(value: item, child: Text(item.label)),
          ],
          onChanged: (value) => save('date_format', value!.index),
        ),
        DropdownButtonFormField<bool>(
          key: ValueKey(use24Hour),
          initialValue: use24Hour,
          decoration: const InputDecoration(labelText: 'Time format'),
          items: const [
            DropdownMenuItem(value: true, child: Text('24-hour')),
            DropdownMenuItem(value: false, child: Text('12-hour')),
          ],
          onChanged: (value) => save('use_24_hour', value! ? 1 : 0),
        ),
        Text(
          '${date.formatter.format(DateTime(2026, 12, 31))} · '
          '${const TimeOfDay(hour: 17, minute: 5).format(context)}',
        ),
      ],
    ),
  );
}
