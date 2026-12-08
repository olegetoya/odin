import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/layout.dart';
import '../../core/day.dart';
import '../tasks/task.dart';
import '../today/dashboard.dart';

class InsightsPage extends StatefulWidget {
  const InsightsPage(this.plan, this.today, this.openDay, {super.key});
  final TaskPlan plan;
  final DateTime today;
  final ValueChanged<DateTime> openDay;
  @override
  State<InsightsPage> createState() => _InsightsPageState();
}

class _InsightsPageState extends State<InsightsPage> {
  String period = 'Week';
  @override
  Widget build(BuildContext context) {
    final today = widget.today;
    final start = switch (period) {
      'Day' => localDay(today),
      'Month' => DateTime(today.year, today.month),
      'Year' => DateTime(today.year),
      'All time' => DateTime(1),
      _ => weekStart(today),
    };
    final items = widget.plan.days.entries
        .where((e) => !e.key.isBefore(start) && !e.key.isAfter(today))
        .expand((e) => e.value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final option in ['Day', 'Week', 'Month', 'Year', 'All time'])
              ChoiceChip(
                label: Text(option),
                selected: period == option,
                onSelected: (_) => setState(() => period = option),
              ),
          ],
        ),
        const SizedBox(height: 14),
        PanelPair(
          Panel(
            'Task completion',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  percent(widget.plan.completion(start, today)),
                  style: Theme.of(context).textTheme.headlineMedium
                      ?.copyWith(color: Theme.of(context).colorScheme.primary),
                ),
                Text(
                  items.isEmpty
                      ? 'No planned tasks in this period.'
                      : '${items.where((t) => t.done).length} of ${items.length} planned tasks complete',
                ),
              ],
            ),
            detail: period,
          ),
          ActivityBoard(widget.plan, today, widget.openDay),
        ),
      ],
    );
  }
}
