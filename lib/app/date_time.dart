import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../features/settings/settings_section.dart';
import '../core/day.dart';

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
  Widget build(BuildContext context) => SettingsSection('Date & time', [
    SettingRow(
      'Date format',
      SettingChoice(date, {
        for (final item in OdinDateFormat.values) item: item.label,
      }, (value) => save('date_format', value!.index)),
    ),
    SettingRow(
      'Time format',
      SettingChoice(use24Hour, const {
        true: '24-hour',
        false: '12-hour',
      }, (value) => save('use_24_hour', value! ? 1 : 0)),
    ),
    Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        '${date.formatter.format(DateTime(2026, 12, 31))} · '
        '${const TimeOfDay(hour: 17, minute: 5).format(context)}',
      ),
    ),
  ]);
}

String formatDateSpan(MaterialLocalizations localization, DateSpan span) {
  final (start, end) = (span.start, span.end);
  final last = localization.formatCompactDate(end);
  if (start == end) return last;
  final first = localization.formatCompactDate(start);
  if (start.year != end.year || localization is! OdinDateLocalizations) {
    return '$first\u2013$last';
  }
  final sameMonth = start.month == end.month;
  final (left, right) = switch (localization.format) {
    OdinDateFormat.dots => (sameMonth ? 'dd' : 'dd.MM', 'dd.MM.yyyy'),
    OdinDateFormat.dayFirst => (sameMonth ? 'dd' : 'dd/MM', 'dd/MM/yyyy'),
    OdinDateFormat.monthFirst => (
      'MM/dd',
      sameMonth ? 'dd/yyyy' : 'MM/dd/yyyy',
    ),
    OdinDateFormat.iso => ('yyyy-MM-dd', sameMonth ? 'dd' : 'MM-dd'),
    OdinDateFormat.monthName => (sameMonth ? 'dd' : 'dd MMM', 'dd MMM yyyy'),
  };
  return '${DateFormat(left, 'en_US').format(start)}\u2013'
      '${DateFormat(right, 'en_US').format(end)}';
}
