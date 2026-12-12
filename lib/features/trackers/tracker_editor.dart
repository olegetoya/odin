import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';

import 'tracker.dart';
import 'tracker_repository.dart';

import 'tracker_icon_picker.dart';

Future<TrackerDraft?> editTracker(
  BuildContext context,
  TrackerSnapshot snapshot,
  DateTime today, [
  Tracker? tracker,
  TrackerRepository? repository,
]) => showDialog<TrackerDraft>(
  context: context,
  builder: (_) => _TrackerEditor(snapshot, today, tracker, repository),
);

class _TrackerEditor extends StatefulWidget {
  const _TrackerEditor(
    this.snapshot,
    this.today,
    this.tracker,
    this.repository,
  );
  final TrackerSnapshot snapshot;
  final DateTime today;
  final Tracker? tracker;
  final TrackerRepository? repository;

  @override
  State<_TrackerEditor> createState() => _TrackerEditorState();
}

class _TrackerEditorState extends State<_TrackerEditor> {
  final form = GlobalKey<FormState>();
  final edited = <TrackerSetting>{};
  bool saving = false;
  String? saveError;
  TrackerGoal? get goal {
    final tracker = widget.tracker;
    return tracker == null
        ? null
        : widget.snapshot.goal(
            tracker,
            trackerSettingsDay(tracker, widget.today),
          );
  }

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
  late String limit = _limitInput(goal?.limit);

  String _limitInput(num? value) {
    if (value == null) return '';
    // SQLite's REAL affinity returns whole count limits as doubles.
    if (unit == TrackerUnit.count && value == value.truncateToDouble()) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  num? get parsedLimit => unit == TrackerUnit.count
      ? int.tryParse(limit.trim())
      : double.tryParse(limit.trim().replaceAll(',', '.'));

  String? _xpValidator(String? value) {
    final parsed = int.tryParse(value?.trim() ?? '');
    return parsed == null || parsed < 0 ? 'Enter zero or more XP' : null;
  }

  Future<void> _save() async {
    if (saving || !form.currentState!.validate()) return;
    final draft = TrackerDraft(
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
      editedSettings: Set.of(edited),
    );
    final tracker = widget.tracker;
    final repository = widget.repository;
    if (tracker == null || repository == null) {
      Navigator.pop(context, draft);
      return;
    }
    setState(() {
      saving = true;
      saveError = null;
    });
    try {
      ({num? value})? expectedLimit;
      if (kind == TrackerKind.limit && edited.contains(TrackerSetting.limit)) {
        final current = await repository.read();
        final today = repository.today;
        final effective = trackerSettingsDay(tracker, today);
        final old = current.goal(tracker, effective)?.limit;
        expectedLimit = (value: old);
        if (!mounted) return;
        if (old != null &&
            draft.limit! > old &&
            !await _confirmLimitIncrease(old, draft.limit!, effective, today)) {
          return;
        }
      }
      if (!mounted) return;
      await repository.edit(tracker.id, draft, expectedLimit: expectedLimit);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => saveError = 'Could not save tracker. Try again.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<bool> _confirmLimitIncrease(
    num old,
    num next,
    DateTime effective,
    DateTime today,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) {
          final theme = Theme.of(context);
          final style = theme.textTheme.headlineSmall;
          final local = MaterialLocalizations.of(context);
          String label(num value) {
            final digits = value.toString().replaceFirst(RegExp(r'\.0$'), '');
            return unit == TrackerUnit.count ? digits : '$digits ${unit.label}';
          }

          return AlertDialog(
            title: const Text('Increase daily limit?'),
            scrollable: true,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text.rich(
                      TextSpan(
                        style: style,
                        children: [
                          TextSpan(text: label(old)),
                          const TextSpan(text: '  →  '),
                          TextSpan(
                            text: label(next),
                            style: TextStyle(color: theme.colorScheme.primary),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Text(
                  'You set this limit for a reason. Are you sure you want to increase it?',
                ),
                Text(
                  effective == today
                      ? 'Applies starting today.'
                      : 'Applies starting ${local.formatFullDate(effective)}.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Increase limit'),
              ),
            ],
          );
        },
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final creating = widget.tracker == null;
    final l = MaterialLocalizations.of(context);
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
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
                    decoration: const InputDecoration(
                      labelText: 'Tracker name',
                    ),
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
                        for (final item in TrackerKind.values)
                          DropdownMenuItem(
                            value: item,
                            child: Text(item.label),
                          ),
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
                      onChanged: (value) {
                        target = value!;
                        edited.add(TrackerSetting.target);
                      },
                    ),
                  if (kind.habit)
                    TextFormField(
                      key: const ValueKey('completion XP'),
                      initialValue: xp,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'XP per completion',
                      ),
                      onChanged: (value) {
                        xp = value;
                        edited.add(TrackerSetting.completionXp);
                      },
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
                      onChanged: (value) {
                        weeklyXp = value;
                        edited.add(TrackerSetting.weeklyXp);
                      },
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
                      onChanged: (value) {
                        limit = value;
                        edited.add(TrackerSetting.limit);
                      },
                      validator: (_) =>
                          parsedLimit == null ||
                              !kind.accepts(parsedLimit, unit)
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
                    ),
                  if (saveError case final error?)
                    Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: saving ? null : _save,
            child: Text(creating ? 'Create tracker' : 'Save'),
          ),
        ],
      ),
    );
  }
}
