import 'task.dart';

typedef ScheduleConflict = ({
  String taskId,
  DateTime day,
  String title,
  int start,
  int? end,
  bool nextDay,
  int? minutes,
});

class ScheduleConflictWarning implements Exception {
  const ScheduleConflictWarning(this.conflicts);
  final List<ScheduleConflict> conflicts;
}

typedef DatedConflict = ({DateTime proposed, ScheduleConflict existing});

class ScheduleBatchWarning implements Exception {
  const ScheduleBatchWarning(
    this.conflicts,
    this.proposed,
    this.checkedThrough,
    this.bounded,
  );
  final Set<DatedConflict> conflicts;
  final int proposed;
  final DateTime checkedThrough;
  final bool bounded;
}

class ScheduleCheckCancelled implements Exception {
  const ScheduleCheckCancelled();
}

int _minute(DateTime day, int minute) =>
    DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/ 60000 +
    minute;

List<ScheduleConflict> conflictsFor(
  DateTime day,
  TaskDraft draft,
  Iterable<Task> existing, {
  String? excludeId,
}) {
  final start = draft.startMinute;
  if (start == null) return [];
  final from = _minute(day, start);
  final until = draft.duration == null ? null : from + draft.duration!;
  final result = <ScheduleConflict>[];
  for (final task in existing) {
    final otherStart = task.startMinute;
    if (task.id == excludeId || otherStart == null || task.legacyTransferred) {
      continue;
    }
    final first = _minute(task.day, otherStart);
    final length = task.draft.duration;
    final last = length == null ? null : first + length;
    final overlaps = switch ((until, last)) {
      (null, null) => from == first,
      (null, final int end) => from >= first && from < end,
      (final int end, null) => first >= from && first < end,
      (final int a, final int b) => from < b && first < a,
    };
    if (!overlaps) continue;
    final overlapStart = from > first ? from : first;
    result.add((
      taskId: task.id,
      day: task.day,
      title: task.title,
      start: otherStart,
      end: task.endMinute,
      nextDay: task.endsNextDay,
      minutes: until == null || last == null
          ? null
          : (until < last ? until : last) - overlapStart,
    ));
  }
  return result;
}
