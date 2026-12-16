import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';

import 'tracker.dart';
import 'tracker_repository.dart';

import 'tracker_icon_picker.dart';
import 'tracker_type_picker.dart';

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
  final nameField = GlobalKey();
  final nameFocus = FocusNode();
  final typeFocus = FocusNode();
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

  @override
  void dispose() {
    nameFocus.dispose();
    typeFocus.dispose();
    super.dispose();
  }

  Future<void> _pickType() async {
    typeFocus.requestFocus();
    final choice = await chooseTrackerType(context, kind);
    if (!mounted || choice == null || choice == kind) return;
    setState(() {
      kind = choice;
      if (!kind.units.contains(unit)) unit = kind.units.first;
    });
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
      limit: kind.threshold ? parsedLimit : null,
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
      if (kind.threshold && edited.contains(TrackerSetting.limit)) {
        final current = await repository.read();
        final today = repository.today;
        final effective = trackerSettingsDay(tracker, today);
        final old = current.goal(tracker, effective)?.limit;
        expectedLimit = (value: old);
        if (!mounted) return;
        if (old != null &&
            kind.violatesThreshold(draft.limit, old) &&
            !await _confirmRelaxedThreshold(
              old,
              draft.limit!,
              effective,
              today,
            )) {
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

  Future<bool> _confirmRelaxedThreshold(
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

          final lowering = kind == TrackerKind.minimum;
          final action = lowering ? 'Lower' : 'Increase';
          final threshold = kind.label.toLowerCase();
          return AlertDialog(
            title: Text('$action daily $threshold?'),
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
                Text(
                  'You set this $threshold for a reason. Are you sure you want to ${action.toLowerCase()} it?',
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
                child: Text('$action $threshold'),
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
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
      canPop: !saving,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          final field = nameField.currentContext;
          if (keyboardOpen && nameFocus.hasFocus && field != null) {
            Scrollable.ensureVisible(field);
          }
          return false;
        },
        child: AlertDialog(
          title: Text(creating ? 'Add tracker' : 'Edit tracker'),
          scrollable: true,
          content: SizedBox(
            width: 360,
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  Semantics(
                    key: nameField,
                    label: 'Tracker name',
                    child: TextFormField(
                      focusNode: nameFocus,
                      autofocus: creating,
                      textCapitalization: TextCapitalization.sentences,
                      initialValue: title,
                      decoration: const InputDecoration(
                        hint: ExcludeSemantics(
                          child: Text(
                            'Tracker name',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        hintFadeDuration: Duration.zero,
                      ),
                      onChanged: (value) => title = value,
                      validator: (value) =>
                          value!.trim().isEmpty ? 'Enter a tracker name' : null,
                    ),
                  ),
                  if (creating)
                    OutlinedButton(
                      focusNode: typeFocus,
                      onPressed: _pickType,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        minimumSize: const Size(0, 52),
                      ),
                      child: Row(
                        spacing: 10,
                        children: [
                          Icon(trackerTypeIcon(kind), size: 21),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Type',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                                Text(kind.label),
                              ],
                            ),
                          ),
                          const Icon(Icons.expand_more, size: 20),
                        ],
                      ),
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
                  if (kind.threshold)
                    TextFormField(
                      key: ValueKey('daily ${kind.label.toLowerCase()}'),
                      initialValue: limit,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText:
                            'Daily ${kind.label.toLowerCase()} (${unit.label})',
                      ),
                      onChanged: (value) {
                        limit = value;
                        edited.add(TrackerSetting.limit);
                      },
                      validator: (_) =>
                          parsedLimit == null ||
                              !kind.accepts(parsedLimit, unit)
                          ? 'Enter a nonnegative ${kind.label.toLowerCase()}'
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
      ),
    );
  }
}
