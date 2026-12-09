import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';

import 'tracker.dart';

import 'tracker_icon_picker.dart';

Future<TrackerDraft?> editTracker(
  BuildContext context,
  TrackerSnapshot snapshot,
  DateTime today, [
  Tracker? tracker,
]) => showDialog<TrackerDraft>(
  context: context,
  builder: (_) => _TrackerEditor(snapshot, today, tracker),
);

class _TrackerEditor extends StatefulWidget {
  const _TrackerEditor(this.snapshot, this.today, this.tracker);
  final TrackerSnapshot snapshot;
  final DateTime today;
  final Tracker? tracker;

  @override
  State<_TrackerEditor> createState() => _TrackerEditorState();
}

class _TrackerEditorState extends State<_TrackerEditor> {
  final form = GlobalKey<FormState>();
  TrackerGoal? get goal =>
      widget.snapshot.goals[widget.tracker?.id]?.lastOrNull;

  late String title = widget.tracker?.title ?? '';
  late TrackerKind kind = widget.tracker?.kind ?? TrackerKind.daily;
  late TrackerUnit unit = widget.tracker?.unit ?? kind.units.first;
  late TrackerIcon icon = widget.tracker?.icon ?? TrackerIcon.check;
  late DateTime start = widget.tracker?.start ?? widget.today;
  late int target = goal?.target ?? TrackerDraft.defaultTarget;
  late String xp = (goal?.completionXp ?? TrackerDraft.defaultCompletionXp)
      .toString();
  late String weeklyXp = (goal?.weeklyXp ?? TrackerDraft.defaultWeeklyXp)
      .toString();
  late String limit = (goal?.limit ?? '').toString();

  num? get parsedLimit => unit == TrackerUnit.count
      ? int.tryParse(limit.trim())
      : double.tryParse(limit.trim().replaceAll(',', '.'));

  String? _xpValidator(String? value) {
    final parsed = int.tryParse(value?.trim() ?? '');
    return parsed == null || parsed < 0 ? 'Enter zero or more XP' : null;
  }

  void _save() {
    if (!form.currentState!.validate()) return;
    Navigator.pop(
      context,
      TrackerDraft(
        title: title,
        kind: kind,
        icon: icon,
        unit: unit,
        start: start,
        target: target,
        completionXp: kind.habit
            ? int.parse(xp.trim())
            : TrackerDraft.defaultCompletionXp,
        weeklyXp: kind == TrackerKind.weekly
            ? int.parse(weeklyXp.trim())
            : TrackerDraft.defaultWeeklyXp,
        limit: kind == TrackerKind.limit ? parsedLimit : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final creating = widget.tracker == null;
    final l = MaterialLocalizations.of(context);
    return AlertDialog(
      title: Text(creating ? 'Add tracker' : 'Edit tracker'),
      content: SizedBox(
        width: 360,
        child: Form(
          key: form,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                TextFormField(
                  autofocus: creating,
                  initialValue: title,
                  decoration: const InputDecoration(labelText: 'Tracker name'),
                  onChanged: (value) => title = value,
                  validator: (value) =>
                      value!.trim().isEmpty ? 'Enter a tracker name' : null,
                ),
                if (creating)
                  DropdownButtonFormField<TrackerKind>(
                    initialValue: kind,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Type'),
                    items: [
                      for (final item in TrackerKind.values.where(
                        (kind) => !kind.legacy,
                      ))
                        DropdownMenuItem(value: item, child: Text(item.label)),
                    ],
                    onChanged: (value) => setState(() {
                      kind = value!;
                      if (!kind.units.contains(unit)) unit = kind.units.first;
                    }),
                  )
                else
                  Text('${kind.label} · ${l.formatMediumDate(start)}'),
                OutlinedButton.icon(
                  onPressed: () async {
                    final choice = await chooseTrackerIcon(context, icon);
                    if (mounted && choice != null) {
                      setState(() => icon = choice);
                    }
                  },
                  icon: TrackerGlyph(icon),
                  label: Text('Icon · ${icon.label}'),
                ),
                if (creating && kind.units.length > 1)
                  DropdownButtonFormField<TrackerUnit>(
                    key: ValueKey(kind),
                    initialValue: unit,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Unit'),
                    items: [
                      for (final item in kind.units)
                        DropdownMenuItem(
                          value: item,
                          child: Text(
                            item.label.isEmpty ? 'No unit' : item.label,
                          ),
                        ),
                    ],
                    onChanged: (value) => setState(() => unit = value!),
                  ),
                if (kind == TrackerKind.weekly)
                  DropdownButtonFormField<int>(
                    initialValue: target,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Completions per week',
                    ),
                    items: [
                      for (var n = 1; n <= 7; n++)
                        DropdownMenuItem(value: n, child: Text('$n')),
                    ],
                    onChanged: (value) => target = value!,
                  ),
                if (kind.habit)
                  TextFormField(
                    key: const ValueKey('completion XP'),
                    initialValue: xp,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'XP per completion',
                    ),
                    onChanged: (value) => xp = value,
                    validator: _xpValidator,
                  ),
                if (kind == TrackerKind.weekly)
                  TextFormField(
                    key: const ValueKey('weekly XP'),
                    initialValue: weeklyXp,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'XP per weekly goal',
                    ),
                    onChanged: (value) => weeklyXp = value,
                    validator: _xpValidator,
                  ),
                if (kind == TrackerKind.limit)
                  TextFormField(
                    key: const ValueKey('daily limit'),
                    initialValue: limit,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Daily limit (${unit.label})',
                    ),
                    onChanged: (value) => limit = value,
                    validator: (_) =>
                        parsedLimit == null || !kind.accepts(parsedLimit, unit)
                        ? 'Enter a nonnegative limit'
                        : null,
                  ),
                if (creating)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.event_outlined),
                      label: Text('Starts ${l.formatMediumDate(start)}'),
                      onPressed: () async {
                        final date = await pickDay(
                          context,
                          start,
                          'Tracker start date',
                        );
                        if (mounted && date != null) {
                          setState(() => start = date);
                        }
                      },
                    ),
                  )
                else if (kind.habit || kind == TrackerKind.limit)
                  const Text('Goal changes take effect next Monday.'),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(creating ? 'Create tracker' : 'Save'),
        ),
      ],
    );
  }
}
