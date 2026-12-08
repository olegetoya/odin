import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/layout.dart';
import '../../core/day.dart';
import '../tasks/task.dart';

String percent(double? value) =>
    value == null ? 'N/A' : '${(value * 100).round()}%';

class Summary extends StatelessWidget {
  const Summary(this.plan, this.today, {super.key});
  final TaskPlan plan;
  final DateTime today;
  @override
  Widget build(BuildContext context) {
    Widget metric(String title, DateTime start) => Panel(
      title,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            percent(plan.completion(start, today)),
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const Text('Task completion', style: TextStyle(color: secondary)),
        ],
      ),
    );
    return PanelPair(
      metric('This week', weekStart(today)),
      metric('This month', DateTime(today.year, today.month)),
      breakpoint: OdinLayout.summaryBreakpoint,
    );
  }
}

class ActivityBoard extends StatelessWidget {
  const ActivityBoard(this.plan, this.today, this.open, {super.key});
  final TaskPlan plan;
  final DateTime today;
  final ValueChanged<DateTime> open;
  static const weeks = 12;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final side = theme.visualDensity == VisualDensity.compact
        ? OdinLayout.compactCell
        : OdinLayout.comfortableCell;
    final start = localDay(weekStart(today), -7 * (weeks - 1));
    final lastDay = localDay(today);
    final dates = MaterialLocalizations.of(context);

    Widget cell(DateTime date) {
      final entries = plan.on(date);
      final value = entries.isEmpty
          ? null
          : entries.where((t) => t.done).length / entries.length;
      final future = date.isAfter(lastDay);
      final status = future
          ? 'Future'
          : value == null
          ? 'No plan'
          : percent(value);
      final label = '${dates.formatMediumDate(date)} · $status';
      final color = future
          ? background
          : value == null
          ? raised
          : Color.lerp(raised, theme.colorScheme.primary, .15 + .85 * value)!;
      return Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Semantics(
          label: label,
          button: true,
          child: InkWell(
            onTap: () => open(date),
            child: SizedBox.square(
              key: ValueKey(date),
              dimension: side,
              child: Ink(
                decoration: BoxDecoration(
                  color: color,
                  border: Border.all(color: border),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: value == null
                    ? Center(
                        child: ExcludeSemantics(
                          child: Text(
                            future ? '·' : '–',
                            style: const TextStyle(
                              color: secondary,
                              fontSize: 10,
                              height: 1,
                            ),
                          ),
                        ),
                      )
                    : null,
              ),
            ),
          ),
        ),
      );
    }

    return Panel(
      'Activity board',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                spacing: OdinLayout.boardGap,
                children: [
                  for (final name in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                    SizedBox(
                      width: 24,
                      height: side,
                      child: Center(
                        child: Text(
                          name,
                          style: const TextStyle(
                            color: secondary,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: OdinLayout.boardGap),
              Flexible(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  primary: false,
                  reverse: true,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Row(
                      spacing: OdinLayout.boardGap,
                      children: [
                        for (var week = 0; week < weeks; week++)
                          Column(
                            spacing: OdinLayout.boardGap,
                            children: [
                              for (var row = 0; row < 7; row++)
                                cell(localDay(start, week * 7 + row)),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            '– No plan     · Future',
            style: TextStyle(fontSize: 11, color: secondary),
          ),
        ],
      ),
      detail: '12 weeks',
    );
  }
}
