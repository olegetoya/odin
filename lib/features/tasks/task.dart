import '../../core/day.dart';
import 'task_series.dart';

class TaskDraft {
  const TaskDraft(
    this.title, {
    this.startMinute,
    this.endMinute,
    this.endsNextDay = false,
    this.reminderMinutes,
  });

  final String title;
  final int? startMinute, endMinute, reminderMinutes;
  final bool endsNextDay;

  int? get duration => startMinute == null || endMinute == null
      ? null
      : endMinute! - startMinute! + (endsNextDay ? 1440 : 0);

  bool get validTime =>
      (startMinute == null || startMinute! >= 0 && startMinute! < 1440) &&
      (endMinute == null
          ? !endsNextDay
          : endMinute! >= 0 &&
                endMinute! < 1440 &&
                duration != null &&
                duration! > 0 &&
                duration! <= 1440) &&
      (reminderMinutes == null || startMinute != null && reminderMinutes! >= 0);
}

class Task {
  const Task(this.data);

  final Map<String, Object?> data;

  String get id => data['id'] as String;
  DateTime get day => DateTime.parse(data['day'] as String);
  String get title => data['title'] as String;
  int get position => data['position'] as int;
  bool get done => data['done'] == 1;
  int? get startMinute => data['start_minute'] as int?;
  int? get reminderMinutes => data['reminder_minutes'] as int?;
  int? get endMinute => data['end_minute'] as int?;
  bool get endsNextDay => data['ends_next_day'] == 1;
  String? get seriesId => data['series_id'] as String?;
  bool get deleted => data['deleted'] == 1;
  bool get legacyTransferred => data['moved_to'] != null;
  String get revision => data['revision'] as String;
  TaskDraft get draft => TaskDraft(
    title,
    startMinute: startMinute,
    endMinute: endMinute,
    endsNextDay: endsNextDay,
    reminderMinutes: reminderMinutes,
  );

  Task change(Map<String, Object?> values) =>
      Task(Map.unmodifiable({...data, ...values}));
}

List<Task> displayTasks(List<Task> tasks) {
  final indexed = tasks.indexed.toList()
    ..sort((a, b) {
      final block = (a.$2.done ? 1 : 0).compareTo(b.$2.done ? 1 : 0);
      if (block != 0) return block;
      final time = (a.$2.startMinute ?? 1440).compareTo(
        b.$2.startMinute ?? 1440,
      );
      if (time != 0) return time;
      final manual = a.$2.position.compareTo(b.$2.position);
      return manual == 0 ? a.$1.compareTo(b.$1) : manual;
    });
  return indexed.map((entry) => entry.$2).toList();
}

class TaskPlan {
  TaskPlan(Iterable<Task> tasks, {this.series = const []})
    : days = Map.unmodifiable(
        _group(
          tasks.where(
            (task) =>
                task.seriesId == null ||
                task.done ||
                series.any(
                  (version) =>
                      version.id == task.seriesId && version.covers(task.day),
                ),
          ),
        ),
      ),
      _overrides = {
        for (final task in tasks)
          if (task.seriesId != null) task.id,
      };

  final Map<DateTime, List<Task>> days;
  final List<TaskSeries> series;
  final Set<String> _overrides;

  static Map<DateTime, List<Task>> _group(Iterable<Task> tasks) {
    final grouped = <DateTime, List<Task>>{};
    for (final task in tasks) {
      if (!task.deleted) grouped.putIfAbsent(task.day, () => []).add(task);
    }
    return grouped.map((day, tasks) => MapEntry(day, List.unmodifiable(tasks)));
  }

  List<Task> on(DateTime day) {
    final date = localDay(day);
    return [
      ...?days[date],
      for (final (index, version) in series.indexed)
        if (version.covers(date) &&
            !_overrides.contains(version.occurrenceId(date)))
          version.occurrence(date).change({'position': (1 << 30) + index}),
    ];
  }

  Iterable<DateTime> get firstCandidates sync* {
    yield* days.keys;
    for (final version in series) {
      if (version.next(version.from) case final day?) yield day;
    }
  }

  Map<DateTime, List<Task>> between(DateTime start, DateTime end) {
    final first = localDay(start), last = localDay(end);
    final result = <DateTime, List<Task>>{
      for (final entry in days.entries)
        if (!entry.key.isBefore(first) && !entry.key.isAfter(last))
          entry.key: [...entry.value],
    };
    for (final (index, version) in series.indexed) {
      for (
        var day = version.next(first);
        day != null && !day.isAfter(last);
        day = version.next(localDay(day, 1))
      ) {
        if (!_overrides.contains(version.occurrenceId(day))) {
          result
              .putIfAbsent(day, () => [])
              .add(
                version.occurrence(day).change({'position': (1 << 30) + index}),
              );
        }
      }
    }
    return result;
  }

  /// Nonempty agenda days, materialized only as the caller requests them.
  Iterable<({DateTime day, List<Task> tasks})> agenda(DateSpan span) sync* {
    final stored =
        days.keys
            .where((day) => !day.isBefore(span.start) && !day.isAfter(span.end))
            .toList()
          ..sort();
    final next = [for (final version in series) version.next(span.start)];
    var index = 0;
    while (true) {
      var day = index < stored.length ? stored[index] : null;
      for (final candidate in next) {
        if (candidate != null && (day == null || candidate.isBefore(day))) {
          day = candidate;
        }
      }
      if (day == null || day.isAfter(span.end)) return;
      if (index < stored.length && stored[index] == day) index++;
      for (var i = 0; i < next.length; i++) {
        if (next[i] == day) next[i] = series[i].next(localDay(day, 1));
      }
      final tasks = on(day);
      if (tasks.isNotEmpty) yield (day: day, tasks: tasks);
    }
  }

  double? completionOn(DateTime day) => _completion(on(day));

  double? completion(DateTime start, DateTime end) =>
      _completion(between(start, end).values.expand((tasks) => tasks).toList());

  double? _completion(List<Task> tasks) => tasks.isEmpty
      ? null
      : tasks.where((task) => task.done).length / tasks.length;
}

class TaskEvent {
  const TaskEvent(this.kind, this.at, this.before, this.after);

  final String kind;
  final DateTime at;
  final Task? before;
  final Task after;
}
