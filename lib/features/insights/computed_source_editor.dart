import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../trackers/tracker.dart';
import 'analytics_panels.dart';
import 'analytics_widget.dart';
import 'charts.dart';
import 'statistics.dart';

Future<ComputedSource?> createComputedSource(
  BuildContext context,
  Statistics stats,
  DateSpan range, {
  ComputedSource? existing,
}) {
  final trackers = stats.facts.trackers.trackers
      .where(ComputedSource.operandAllowed)
      .toList();
  Tracker? left = trackers
      .where((item) => item.id == existing?.leftId)
      .firstOrNull;
  Tracker? right = trackers
      .where((item) => item.id == existing?.rightId)
      .firstOrNull;
  var title = existing?.title ?? '';
  var operation = existing?.operation ?? ComputedOperation.sum;
  return showDialog<ComputedSource>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final compatible = left == null
            ? <Tracker>[]
            : trackers
                  .where((tracker) => ComputedSource.compatible(left!, tracker))
                  .toList();
        final definition =
            left == null || right == null || !compatible.contains(right)
            ? null
            : ComputedSource(
                id: 'preview',
                title: title.trim(),
                leftId: left!.id,
                rightId: right!.id,
                operation: operation,
              );
        final data = definition?.series(stats, range);
        Widget field(
          String name,
          Tracker? current,
          List<Tracker> choices,
          ValueChanged<Tracker?> select,
        ) => DropdownButtonFormField<Tracker>(
          key: ValueKey((name, current)),
          initialValue: current,
          isExpanded: true,
          decoration: InputDecoration(labelText: name),
          items: [
            for (final item in choices)
              DropdownMenuItem(
                value: item,
                child: Text(
                  '${item.title} · ${item.unit.label}${item.archived == null ? '' : ' · Archived'}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: choices.isEmpty ? null : select,
        );
        return AlertDialog(
          scrollable: true,
          title: Text(
            existing == null
                ? 'Create combined source'
                : 'Edit combined source',
          ),
          content: SizedBox(
            width: 410,
            child: Column(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (trackers.length < 2)
                  const Text(
                    'Add two compatible Counter, Duration, or Limit trackers to compute a source.',
                  ),
                TextFormField(
                  initialValue: title,
                  decoration: const InputDecoration(labelText: 'Name'),
                  onChanged: (value) => update(() => title = value),
                ),
                field(
                  'First tracker',
                  left,
                  trackers,
                  (value) => update(() {
                    left = value;
                    right = null;
                  }),
                ),
                field(
                  'Second tracker',
                  right,
                  compatible,
                  (value) => update(() => right = value),
                ),
                DropdownButtonFormField<ComputedOperation>(
                  initialValue: operation,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Operation'),
                  items: [
                    for (final item in ComputedOperation.values)
                      DropdownMenuItem(value: item, child: Text(item.label)),
                  ],
                  onChanged: (value) => update(() => operation = value!),
                ),
                const Text(
                  'Only dates with a recorded value in both trackers contribute.',
                  style: TextStyle(color: secondary),
                ),
                if (data != null) ...[
                  Text(
                    '${data.length} / ${calendarDays(stats.elapsed(range))} days · ${left!.unit.label}',
                  ),
                  if (data.isNotEmpty)
                    Text(
                      'Latest · ${shortNumber(data.last.value!)} ${left!.unit.label} · ${spanLabel(context, (start: data.last.day, end: data.last.day))}',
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
              onPressed: definition == null || definition.title.isEmpty
                  ? null
                  : () => Navigator.pop(
                      context,
                      ComputedSource(
                        id: existing?.id,
                        title: definition.title,
                        leftId: definition.leftId,
                        rightId: definition.rightId,
                        operation: definition.operation,
                      ),
                    ),
              child: Text(existing == null ? 'Create source' : 'Save changes'),
            ),
          ],
        );
      },
    ),
  );
}
