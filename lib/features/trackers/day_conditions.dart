import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/day_picker.dart';
import '../../core/day.dart';
import '../../app/undo.dart';
import 'tracker.dart';
import 'tracker_repository.dart';

class StreakFreezeButton extends StatelessWidget {
  const StreakFreezeButton(
    this.data,
    this.repository, {
    this.compact = false,
    required this.day,
    super.key,
  });

  final TrackerSnapshot data;
  final TrackerRepository repository;
  final bool compact;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final active = data.activeFreeze(day) != null;
    final accent = Theme.of(context).colorScheme.primary;
    return Tooltip(
      message: active ? 'End Streak Freeze' : 'Start Streak Freeze',
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: active ? accent : context.odin.border),
          backgroundColor: active ? accent.withValues(alpha: .14) : null,
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        onPressed: () => changeStreakFreeze(context, data, repository, day),
        icon: const Icon(Icons.ac_unit, size: 17),
        label: Text(
          active
              ? 'Frozen'
              : compact
              ? 'Freeze'
              : 'Streak Freeze',
        ),
      ),
    );
  }
}

class FreezeIndicator extends StatelessWidget {
  const FreezeIndicator(this.period, {this.active = true, super.key});
  final IllnessPeriod period;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final label = active ? 'Streak Freeze active' : 'Streak Freeze';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.ac_unit, size: 15, color: context.odin.secondary),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            period.reason == null ? label : '$label · ${period.reason!}',
            maxLines: active ? 2 : null,
            overflow: active ? TextOverflow.ellipsis : null,
            style: TextStyle(color: context.odin.secondary),
          ),
        ),
      ],
    );
  }
}

Future<void> changeStreakFreeze(
  BuildContext context,
  TrackerSnapshot data,
  TrackerRepository repository,
  DateTime day,
) async {
  final today = localDay(day);
  final active = data.activeFreeze(today);
  final scheduled = data.scheduledFreeze(today);
  final period = active ?? scheduled;
  if (period != null) {
    final action = await showDialog<String>(
      context: context,
      builder: (context) {
        final l = MaterialLocalizations.of(context);
        return AlertDialog(
          scrollable: true,
          title: Text(
            active != null ? 'Streak Freeze active' : 'Scheduled Streak Freeze',
          ),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Text('Starts ${l.formatCompactDate(period.start)}'),
              Text(
                period.end == null
                    ? 'Until manually ended'
                    : 'Streaks protected until ${l.formatCompactDate(localDay(period.end!, -1))}',
              ),
              if (period.reason != null) Text(period.reason!),
              if (active != null)
                const Text(
                  'Ending the freeze resumes the usual streak rules today.',
                ),
              if (active != null && scheduled != null)
                Text(
                  'Next freeze starts ${l.formatCompactDate(scheduled.start)}.',
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            if (active == null)
              TextButton(
                onPressed: () => Navigator.pop(context, 'edit'),
                child: const Text('Change dates'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'end'),
              child: Text(
                active == null ? 'Cancel scheduled freeze' : 'End freeze',
              ),
            ),
          ],
        );
      },
    );
    if (!context.mounted || action == null) return;
    if (action == 'end') {
      await runChange(
        context,
        () => repository.endFreeze(
          start: period.start,
          scheduled: active == null,
        ),
      );
      return;
    }
  }

  var start = scheduled?.start ?? today;
  DateTime? end = scheduled?.end == null ? null : localDay(scheduled!.end!, -1);
  var finite = end != null;
  var reason = scheduled?.reason ?? '';
  final saved = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final l = MaterialLocalizations.of(context);
        return AlertDialog(
          scrollable: true,
          title: Text(
            scheduled == null ? 'Start Streak Freeze' : 'Change Streak Freeze',
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                DropdownButtonFormField<bool>(
                  initialValue: finite,
                  isExpanded: true,
                  isDense: false,
                  itemHeight: null,
                  decoration: const InputDecoration(labelText: 'Freeze mode'),
                  items: const [
                    DropdownMenuItem(
                      value: false,
                      child: Text('Until manually ended'),
                    ),
                    DropdownMenuItem(value: true, child: Text('Date range')),
                  ],
                  onChanged: (value) => update(() {
                    finite = value!;
                    if (finite) end ??= start;
                  }),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Start date'),
                  subtitle: Text(l.formatCompactDate(start)),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final date = await pickDay(
                      context,
                      start,
                      'Start date',
                      earliest: today,
                    );
                    if (date == null || !context.mounted) return;
                    update(() {
                      start = date;
                      if (end?.isBefore(date) ?? false) end = date;
                    });
                  },
                ),
                if (finite)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('End date'),
                    subtitle: Text(l.formatCompactDate(end!)),
                    trailing: const Icon(Icons.calendar_today),
                    onTap: () async {
                      final date = await pickDay(
                        context,
                        end!,
                        'End date',
                        earliest: start,
                      );
                      if (date != null && context.mounted) {
                        update(() => end = date);
                      }
                    },
                  ),
                TextFormField(
                  initialValue: reason,
                  textCapitalization: TextCapitalization.sentences,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Reason (optional)',
                  ),
                  onChanged: (value) => reason = value,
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
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                scheduled != null
                    ? 'Save changes'
                    : start.isAfter(today)
                    ? 'Schedule freeze'
                    : 'Start freeze',
              ),
            ),
          ],
        );
      },
    ),
  );
  if (!context.mounted || saved != true) return;
  await runChange(
    context,
    () => repository.scheduleFreeze(
      start: start,
      through: finite ? end : null,
      reason: reason,
      replacing: scheduled?.start,
    ),
  );
}
