import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/layout.dart';
import '../../core/day.dart';
import '../insights/statistics.dart';
import '../tasks/task.dart';

String percent(double? value) =>
    value == null ? 'N/A' : '${(value * 100).round()}%';

class Summary extends StatelessWidget {
  const Summary(
    this.statistics, {
    this.vertical = false,
    this.expand = false,
    super.key,
  });
  final Statistics statistics;
  final bool vertical;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final today = statistics.today;
    Widget metric(String title, DateTime start) {
      final counts = statistics.taskCounts((start: start, end: today));
      final completion = fraction(counts.completed, counts.planned);
      return Column(
        spacing: 4,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(color: context.odin.secondary)),
          Text(
            percent(completion),
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (completion == null)
            SizedBox(
              height: 4,
              width: double.infinity,
              child: ColoredBox(color: context.odin.progressTrack),
            )
          else
            LinearProgressIndicator(
              value: completion,
              minHeight: progressThickness,
              semanticsLabel: title,
            ),
          Text(
            '${counts.completed} / ${counts.planned} tasks',
            style: TextStyle(color: context.odin.secondary, fontSize: 12),
          ),
        ],
      );
    }

    final week = metric('This week', weekStart(today));
    final month = metric('This month', DateTime(today.year, today.month));
    return Panel(
      'Task completion',
      vertical
          ? Column(
              spacing: 8,
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                week,
                Divider(color: context.odin.border, height: 8),
                month,
              ],
            )
          : Row(
              spacing: 14,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: week),
                Expanded(child: month),
              ],
            ),
      expandContent: expand,
    );
  }
}

typedef HeatDatum = ({String status, double? intensity, String marker});

class ActivityBoard extends StatelessWidget {
  const ActivityBoard(
    this.plan,
    this.today,
    this.open, {
    this.detailFor,
    this.end,
    this.visibleWeeks = weeks,
    this.fitWeeks = false,
    this.availableWidth,
    this.titleAction,
    this.selectedDates,
    this.legend = '– No plan     · Future',
    super.key,
  });
  final TaskPlan plan;
  final DateTime today;
  final ValueChanged<DateTime> open;
  static const weeks = 12;
  final HeatDatum Function(DateTime)? detailFor;
  final DateTime? end;
  final int visibleWeeks;
  final bool fitWeeks;
  final double? availableWidth;
  final Widget? titleAction;
  final ({DateTime start, DateTime end})? selectedDates;
  final String legend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final side = theme.visualDensity == VisualDensity.compact
        ? OdinLayout.compactCell
        : OdinLayout.comfortableCell;
    final lastDay = localDay(today);
    final dates = MaterialLocalizations.of(context);

    Widget cell(DateTime date) {
      final selected = selectedDates;
      if (selected != null &&
          (date.isBefore(selected.start) || date.isAfter(selected.end))) {
        return SizedBox.square(dimension: side);
      }
      final entries = plan.on(date);
      final plain = entries.isEmpty
          ? null
          : entries.where((t) => t.done).length / entries.length;
      final future = date.isAfter(lastDay);
      final datum =
          detailFor?.call(date) ??
          (
            status: future
                ? 'Future'
                : plain == null
                ? 'No plan'
                : percent(plain),
            intensity: future ? null : plain,
            marker: future
                ? '·'
                : plain == null
                ? '–'
                : '',
          );
      final label = '${dates.formatMediumDate(date)} · ${datum.status}';
      final color = datum.intensity == null
          ? (future ? context.odin.background : context.odin.raised)
          : Color.lerp(
              context.odin.raised,
              theme.colorScheme.primary,
              .18 + .82 * datum.intensity!.clamp(0, 1),
            )!;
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
                  border: Border.all(color: context.odin.border),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: datum.marker.isNotEmpty
                    ? Center(
                        child: ExcludeSemantics(
                          child: Text(
                            datum.marker,
                            style: TextStyle(
                              color: context.odin.secondary,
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

    Widget board(double width) {
      final count = fitWeeks
          ? ((width - 2 * (Panel.inset + Panel.outline) - 24) /
                    (side + OdinLayout.boardGap))
                .floor()
                .clamp(1, 520)
          : visibleWeeks;
      final start = localDay(weekStart(end ?? today), -7 * (count - 1));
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
                            style: TextStyle(
                              color: context.odin.secondary,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: OdinLayout.boardGap),
                Expanded(
                  child: Align(
                    alignment: fitWeeks
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      primary: false,
                      reverse: true,
                      child: Material(
                        type: MaterialType.transparency,
                        child: Row(
                          spacing: OdinLayout.boardGap,
                          children: [
                            for (var week = 0; week < count; week++)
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
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              legend,
              style: TextStyle(fontSize: 11, color: context.odin.secondary),
            ),
          ],
        ),
        titleAction: titleAction,
        trailingTitleAction: true,
        detail: '$count ${count == 1 ? 'week' : 'weeks'}',
      );
    }

    if (!fitWeeks) return board(0);
    if (availableWidth case final width?) return board(width);
    return LayoutBuilder(
      builder: (_, constraints) => board(constraints.maxWidth),
    );
  }
}
