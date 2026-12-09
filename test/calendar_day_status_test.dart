import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/calendar/calendar_day_status.dart';
import 'package:odin/features/reviews/review_facts.dart';
import 'package:odin/features/reviews/review_repository.dart';
import 'package:odin/features/reviews/review_workspace.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

void main() {
  test('Calendar presents current work and dated review policy without changing DayStatus', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final today = DateTime(2026, 12, 9);
    final yesterday = DateTime(2026, 12, 8);
    final earlier = DateTime(2026, 12, 7);
    final future = DateTime(2026, 12, 10);
    var reviewClock = yesterday;
    final tasks = TaskRepository(db, clock: () => today);
    final trackers = TrackerRepository(db, clock: () => today);
    final reviews = ReviewRepository(db, clock: () => reviewClock);
    final workspace = ReviewWorkspace(tasks, trackers, reviews);
    await reviews.observe(yesterday);
    await reviews.setMode(ReviewKind.daily, true);
    for (final day in [earlier, yesterday, today]) {
      await tasks.add(day, [
        const TaskDraft('First'),
        const TaskDraft('Second'),
      ]);
    }

    DayReviewSummary day(ReviewFacts facts, DateTime date) => facts.on(date);
    ({String label, bool reviewPending}) presented(
      ReviewFacts facts,
      DateTime date,
    ) => calendarDayStatus(day(facts, date), today, facts.history.firstUse);

    var facts = await workspace.read();
    expect(presented(facts, earlier), (
      label: 'Not completed',
      reviewPending: false,
    ));
    expect(presented(facts, yesterday), (
      label: 'Missed day',
      reviewPending: true,
    ));
    expect(presented(facts, today), (
      label: 'In progress',
      reviewPending: true,
    ));
    expect(presented(facts, future), (label: 'Upcoming', reviewPending: false));
    expect(presented(facts, DateTime(2026, 12, 6)), (
      label: 'No plan',
      reviewPending: false,
    ));

    await tasks.complete(day(facts, yesterday).tasks.first, true);
    await tasks.complete(day(facts, today).tasks.first, true);
    facts = await workspace.read();
    expect(
      day(facts, yesterday).status(today, facts.history.firstUse),
      DayStatus.unconfirmed,
    );
    expect(presented(facts, yesterday), (
      label: 'Partially completed',
      reviewPending: true,
    ));
    expect(presented(facts, today).label, 'In progress');

    reviewClock = today;
    await reviews.setMode(ReviewKind.daily, false);
    facts = await workspace.read();
    expect(presented(facts, today), (
      label: 'In progress',
      reviewPending: false,
    ));
    expect(presented(facts, yesterday).reviewPending, isTrue);
    await tasks.complete(day(facts, today).tasks.last, true);
    facts = await workspace.read();
    expect(presented(facts, today), (
      label: 'Perfect day',
      reviewPending: false,
    ));

    await trackers.setRest(today, RestScope.tasksAndHabits);
    expect(presented(await workspace.read(), today).label, 'Rest day');
    await trackers.setFreezeEnabled(true);
    await trackers.setFreeze(true);
    expect(presented(await workspace.read(), today).label, 'Frozen');
  });
}
