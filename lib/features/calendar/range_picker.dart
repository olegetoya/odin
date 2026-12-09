import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';
import '../../core/day.dart';

DateSpan orderedDays(DateTime a, DateTime b) =>
    a.isAfter(b) ? (start: b, end: a) : (start: a, end: b);

Future<DateSpan?> pickPlannerRange(BuildContext context, DateSpan initial) {
  var start = initial.start, end = initial.end;
  return showDialog<DateSpan>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final dates = MaterialLocalizations.of(context);
        Future<void> pick(bool first) async {
          final result = await pickDay(
            context,
            first ? start : end,
            first ? 'Start date' : 'End date',
          );
          if (!context.mounted || result == null) return;
          update(() {
            if (first) {
              start = result;
            } else {
              end = result;
            }
          });
        }

        return AlertDialog(
          title: const Text('Select range'),
          scrollable: true,
          content: SizedBox(
            width: 350,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Start date'),
                  subtitle: Text(dates.formatCompactDate(start)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pick(true),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('End date'),
                  subtitle: Text(dates.formatCompactDate(end)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pick(false),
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
              onPressed: () => Navigator.pop(context, orderedDays(start, end)),
              child: const Text('Apply range'),
            ),
          ],
        );
      },
    ),
  );
}
