import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odin/core/day.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/reviews/review_facts.dart';
import 'package:odin/features/reviews/review_repository.dart';
import 'package:odin/features/reviews/review_schedule.dart';
import 'package:odin/features/reviews/review_workspace.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

final monday = DateTime(2026, 12, 7);
DateTime date(int offset) => localDay(monday, offset);

TrackerDraft trackerDraft(TrackerKind kind, DateTime start) => TrackerDraft(
  title: kind.label,
  kind: kind,
  icon: TrackerIcon.check,
  unit: kind.units.first,
  start: start,
  target: 2,
);

void main() {
  group('Review workspace', () {
    late OdinDatabase db;
    late DateTime clock;
    late ReviewWorkspace workspace;
    late ReviewRepository reviews;
    late TaskRepository tasks;
    late TrackerRepository trackers;

    setUp(() async {
      clock = date(17);
      db = OdinDatabase(NativeDatabase.memory());
      reviews = ReviewRepository(db, clock: () => clock);
      tasks = TaskRepository(db);
      trackers = TrackerRepository(db, clock: () => clock);
      workspace = ReviewWorkspace(tasks, trackers, reviews);
      await reviews.observe(monday);
      clock = monday;
      await reviews.setMode(ReviewKind.daily, true);
      await reviews.setMode(ReviewKind.weekly, true);
      clock = date(17);
    });
    tearDown(() => db.close());

    Future<Tracker> create(TrackerKind kind, DateTime start) async {
      await trackers.create(trackerDraft(kind, start));
      return (await trackers.read()).trackers.last;
    }

    test('Draft and check-in preserve canonical task and typed tracker facts', () async {
      final daily = await create(TrackerKind.daily, monday);
      final weekly = await create(TrackerKind.weekly, monday);
      final numeric = await create(TrackerKind.numeric, monday);
      await create(TrackerKind.text, date(2));
      await tasks.add(monday, [const TaskDraft('One')]);
      final task = (await tasks.read()).on(monday).single;
      await tasks.complete(task, true);
      await trackers.setValue(numeric.id, monday, 0);
      await reviews.checkIn(monday, ReviewMood.good);
      await reviews.checkInNote(monday, 'OK');
      var facts = await workspace.read();
      expect(facts.on(monday).reviewLabel, 'Quick check-in');
      expect(facts.consistency(clock), (current: 0, best: 0));
      expect(facts.trackers.entry(daily, monday), isNull);
      await reviews.startDaily(monday);
      await reviews.reflect(monday, '  Kept a note  ');
      expect(facts.trackers.value(daily, monday), false);
      facts = await workspace.read();
      final draft = facts.on(monday);
      expect(draft.reviewLabel, 'Draft');
      expect(draft.record?.reflection, 'Kept a note');
      expect(draft.record?.note, 'OK');
      expect(draft.active.map((tracker) => tracker.id), [
        daily.id,
        weekly.id,
        numeric.id,
      ]);
      expect((draft.trackerValues, draft.completeTasks), (1, 1));
      expect(facts.trackers.entry(daily, monday), isNull);
      expect(facts.trackers.entry(numeric, monday)?.value, 0);
      expect(await workspace.finishDay(monday, clock), isTrue);
      expect(await workspace.finishDay(monday, clock), isFalse);
      expect(
        (await workspace.read()).on(monday).status(clock, monday),
        DayStatus.partial,
      );
      await trackers.setValue(daily.id, monday, true);
      expect(
        (await workspace.read()).on(monday).status(clock, monday),
        DayStatus.perfect,
      );
      await trackers.setValue(daily.id, monday, null);
      expect((await workspace.read()).on(monday).completed, isTrue);
      expect(
        (await workspace.read()).on(monday).status(clock, monday),
        DayStatus.partial,
      );
      await trackers.setValue(daily.id, monday, true);
      expect((await workspace.read()).on(monday).completed, isTrue);
      final events = await db
          .customSelect(
            "SELECT id FROM sync_outbox WHERE kind = 'review.daily.completed'",
          )
          .get();
      expect(events, hasLength(1));
    });

    test('No plan, skipped days, missed tasks, rest and illness have distinct statuses', () async {
      final daily = await create(TrackerKind.daily, monday);
      await tasks.add(date(1), [const TaskDraft('Missed task')]);
      await trackers.setValue(daily.id, date(1), false);
      await workspace.finishDay(date(1), clock);
      await trackers.setValue(daily.id, date(2), true);
      await workspace.finishDay(date(2), clock);
      await reviews.checkIn(date(3), ReviewMood.bad);
      clock = date(4);
      await trackers.setRest(date(4), RestScope.tasks);
      await trackers.setRest(date(5), RestScope.tasksAndHabits);
      expect(await workspace.finishDay(date(5), clock), isFalse);
      clock = date(6);
      expect(await workspace.finishDay(date(5), clock), isTrue);
      await trackers.setFreeze(true);
      expect(await workspace.finishDay(date(6), clock), isTrue);
      final facts = await workspace.read();
      expect(
        [for (var i = 0; i <= 6; i++) facts.on(date(i)).status(clock, monday)],
        [
          DayStatus.missed,
          DayStatus.failed,
          DayStatus.unplanned,
          DayStatus.unconfirmed,
          DayStatus.rest,
          DayStatus.rest,
          DayStatus.frozen,
        ],
      );
      expect(facts.on(date(-3)).status(clock, monday), DayStatus.unplanned);
      expect(facts.on(date(2)).tasks, isEmpty);
      expect(facts.consistency(clock), (current: 2, best: 2));
    });

    test('Calendar boundary, after-midnight continuation and welcome grace do not shift history', () async {
      final sunday = date(6);
      clock = DateTime(2026, 12, 14, 1);
      await reviews.startDaily(sunday);
      var facts = await workspace.read();
      const schedule = ReviewSchedule({});
      expect(schedule.previousDraft(clock, facts), sunday);
      expect(schedule.due(clock, facts, planningDone: false), {
        ReviewReminder.daily: sunday,
        ReviewReminder.weeklyReview: monday,
        ReviewReminder.weeklyPlanning: date(7),
      });
      expect(
        schedule
            .due(clock, facts, planningDone: true)
            .containsKey(ReviewReminder.weeklyPlanning),
        isFalse,
      );
      expect(facts.missedSinceLastReview(clock).first, date(5));
      expect(schedule.previousDraft(DateTime(2026, 12, 14, 2), facts), isNull);
      expect(
        schedule.due(DateTime(2026, 12, 14, 2), facts, planningDone: false),
        isEmpty,
      );
      expect(await workspace.finishDay(sunday, clock), isTrue);
      facts = await workspace.read();
      expect(schedule.previousDraft(clock, facts), isNull);
      expect(facts.history.daily[date(7)], isNull);
      expect(facts.consistency(clock).current, 1);
      await reviews.acknowledgeWelcome(clock);
      expect((await workspace.read()).missedSinceLastReview(clock), isEmpty);
    });

    test('Weekly summary and average derive from completed weeks and react to historical edits', () async {
      final weekly = await create(TrackerKind.weekly, monday);
      await tasks.add(date(0), [
        const TaskDraft('Keep'),
        const TaskDraft('Move'),
      ]);
      final source = (await tasks.read()).on(monday);
      await tasks.complete(source.first, true);
      await tasks.move(monday, date(7), {source.last.id});
      await trackers.setValue(weekly.id, monday, true);
      await trackers.setValue(weekly.id, date(2), true);
      await workspace.finishDay(monday, clock);
      await workspace.finishDay(date(7), clock);
      await reviews.weeklyText(
        monday,
        wentWell: true,
        value: 'Real reflection',
      );
      await reviews.completeWeekly(monday);
      var facts = await workspace.read();
      var summary = facts.week(monday, clock);
      expect(
        (
          summary.planned,
          summary.completedTasks,
          summary.completion,
          summary.perfectDays,
          summary.reports,
        ),
        (2, 1, .5, 0, 1),
      );
      expect(
        (
          summary.habits.single.progress.weekCount,
          summary.habits.single.progress.weekTarget,
        ),
        (2, 2),
      );
      expect(facts.weeklyAverage(clock), (
        planned: 1.5,
        completed: .5,
        weeks: 2,
      ));
      final moved = (await tasks.read()).on(date(7)).single;
      await tasks.complete(moved, true);
      facts = await workspace.read();
      summary = facts.week(date(7), clock);
      expect((summary.completion, summary.perfectDays), (1, 1));
      expect(facts.weeklyAverage(clock)?.completed, 1);
      expect(facts.history.weekly[monday]?.wentWell, 'Real reflection');
      expect(facts.week(date(14), clock).completion, isNull);
    });
  });

  test('Migration v3 to v4 keeps task and tracker inputs and persists report drafts', () async {
    final folder = await Directory.systemTemp.createTemp('odin-reviews-test');
    addTearDown(() => folder.delete(recursive: true));
    final file = File.fromUri(folder.uri.resolve('odin.sqlite'));
    OdinDatabase db = _V3Database(NativeDatabase(file));
    try {
      await TaskRepository(db).add(monday, [const TaskDraft('Keep me')]);
      final trackers = TrackerRepository(db, clock: () => monday);
      await trackers.create(trackerDraft(TrackerKind.boolean, monday));
      final tracker = (await trackers.read()).trackers.single;
      await trackers.setValue(tracker.id, monday, false);
      await db.close();
      db = OdinDatabase(NativeDatabase(file));
      final reviews = ReviewRepository(db);
      await reviews.startDaily(monday);
      await reviews.reflect(monday, 'Continue later');
      await db.close();
      db = OdinDatabase(NativeDatabase(file));
      final facts = await ReviewWorkspace(
        TaskRepository(db),
        TrackerRepository(db),
        ReviewRepository(db),
      ).read();
      expect(facts.on(monday).tasks.single.title, 'Keep me');
      expect(facts.trackers.entry(tracker, monday)?.value, false);
      expect(facts.on(monday).record?.reflection, 'Continue later');
      expect(facts.on(monday).completed, isFalse);
    } finally {
      await db.close();
    }
  });
}

class _V3Database extends OdinDatabase {
  _V3Database(super.executor);
  @override
  int get schemaVersion => 3;
}
