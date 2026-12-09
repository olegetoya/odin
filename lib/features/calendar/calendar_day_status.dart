import '../../core/day.dart';
import '../reviews/review_facts.dart';

({String label, bool reviewPending}) calendarDayStatus(
  DayReviewSummary summary,
  DateTime today,
  DateTime? firstUse,
) {
  final date = localDay(today);
  if (summary.day.isAfter(date)) {
    return (label: 'Upcoming', reviewPending: false);
  }
  final status = summary.status(date, firstUse);
  final label = switch (status) {
    DayStatus.rest => 'Rest day',
    DayStatus.frozen => 'Frozen',
    DayStatus.perfect => 'Perfect day',
    _ when summary.day == date => 'In progress',
    DayStatus.partial => 'Partially completed',
    DayStatus.failed => 'Not completed',
    DayStatus.missed => 'Missed day',
    DayStatus.unplanned => 'No plan',
    DayStatus.unconfirmed when summary.tasks.isEmpty => 'No plan',
    DayStatus.unconfirmed =>
      summary.completeTasks > 0 ||
              summary.requiredHabits.any(
                (habit) => summary.trackers.value(habit, summary.day) == true,
              )
          ? 'Partially completed'
          : 'Not completed',
  };
  final reviewPending =
      summary.reviewRequired &&
      !summary.completed &&
      (summary.day == date ||
          summary.hasData ||
          (firstUse != null && !summary.day.isBefore(firstUse)));
  return (label: label, reviewPending: reviewPending);
}
