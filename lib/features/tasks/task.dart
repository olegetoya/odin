import '../../core/day.dart';

class TaskDraft {
  const TaskDraft(this.title, {this.startMinute, this.reminderMinutes});

  final String title;
  final int? startMinute;
  final int? reminderMinutes;

  static List<TaskDraft> lines(String input) => [
    for (final line in input.split(RegExp(r'\r\n?|\n')))
      if (line.trim().isNotEmpty) TaskDraft(line.trim()),
  ];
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
  String? get sourceId => data['source_id'] as String?;
  String get revision => data['revision'] as String;
  DateTime? get movedTo => DateTime.tryParse(data['moved_to'] as String? ?? '');
  bool get pending => !done && movedTo == null;

  Task change(Map<String, Object?> values) =>
      Task(Map.unmodifiable({...data, ...values}));
}

List<Task> displayTasks(List<Task> tasks) {
  int group(Task task) => task.movedTo != null
      ? 2
      : task.done
      ? 1
      : 0;
  final indexed = tasks.indexed.toList()
    ..sort((a, b) {
      final block = group(a.$2).compareTo(group(b.$2));
      if (block != 0) return block;
      if (a.$2.movedTo == null) {
        final time = (a.$2.startMinute ?? 1440).compareTo(
          b.$2.startMinute ?? 1440,
        );
        if (time != 0) return time;
      }
      final manual = a.$2.position.compareTo(b.$2.position);
      return manual == 0 ? a.$1.compareTo(b.$1) : manual;
    });
  return indexed.map((entry) => entry.$2).toList();
}

class TaskPlan {
  TaskPlan(Iterable<Task> tasks) : days = Map.unmodifiable(_group(tasks));

  final Map<DateTime, List<Task>> days;

  static Map<DateTime, List<Task>> _group(Iterable<Task> tasks) {
    final grouped = <DateTime, List<Task>>{};
    for (final task in tasks) {
      grouped.putIfAbsent(task.day, () => []).add(task);
    }
    return grouped.map((day, tasks) => MapEntry(day, List.unmodifiable(tasks)));
  }

  List<Task> on(DateTime day) => days[localDay(day)] ?? const [];

  double? completionOn(DateTime day) => _completion(on(day));

  double? completion(DateTime start, DateTime end) {
    final tasks = days.entries
        .where(
          (entry) =>
              !entry.key.isBefore(localDay(start)) &&
              !entry.key.isAfter(localDay(end)),
        )
        .expand((entry) => entry.value);
    return _completion(tasks.toList());
  }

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
