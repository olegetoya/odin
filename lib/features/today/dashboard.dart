import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/layout.dart';
import '../../core/day.dart';
import '../tasks/task.dart';

String percent(double? value) =>
    value == null ? 'N/A' : '${(value * 100).round()}%';

typedef HeatDatum = ({String status, double? intensity, String marker});

class ActivityBoard extends StatelessWidget {
  const ActivityBoard(
    this.plan,
    this.today,
    this.open, {
    this.detailFor,
    this.end,
    this.visibleWeeks = weeks,
    this.titleAction,
    this.title = 'Activity board',
    this.displayedRange,
    this.pager,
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
  final Widget? titleAction, pager;
  final String title;
  final String? displayedRange;
  static const weekdayWidth = 24.0;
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

    final count = visibleWeeks;
    final start = localDay(weekStart(end ?? today), -7 * (count - 1));
    return Panel(
      title,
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
                      width: weekdayWidth,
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
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  legend,
                  style: TextStyle(fontSize: 11, color: context.odin.secondary),
                ),
              ),
              ?pager,
            ],
          ),
        ],
      ),
      titleAction: titleAction,
      trailingTitleAction: true,
      headerGap: displayedRange == null ? 14 : 6,
      detail: displayedRange ?? '$count ${count == 1 ? 'week' : 'weeks'}',
    );
  }
}
