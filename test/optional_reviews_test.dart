import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/features/today/dashboard_layout.dart';
import 'package:odin/core/day.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/reviews/review_facts.dart';
import 'package:odin/features/reviews/review_repository.dart';
import 'package:odin/features/reviews/review_schedule.dart';
import 'package:odin/features/reviews/review_workspace.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

class _VersionSix extends OdinDatabase {
  _VersionSix(super.executor);
  @override
  int get schemaVersion => 6;
}

void main() {
  test('Review policy changes apply from their recorded date and keep facts and report counts', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var clock = DateTime(2026, 12, 7, 12);
    final monday = localDay(clock);
    final tasks = TaskRepository(db);
    final reviews = ReviewRepository(db, clock: () => clock);
    final workspace = ReviewWorkspace(tasks, TrackerRepository(db), reviews);
    await reviews.observe(monday);
    final days = List.generate(4, (i) => localDay(monday, i));
    for (final day in days) {
      await tasks.add(day, [const TaskDraft('Read')]);
      await tasks.complete((await tasks.read()).on(day).single, true);
    }
    await reviews.setMode(ReviewKind.weekly, true);
    var facts = await workspace.read();
    expect(facts.history.enabled(ReviewKind.daily, monday), isFalse);
    expect(facts.history.enabled(ReviewKind.weekly, monday), isTrue);
    expect(facts.on(monday).status(clock, monday), DayStatus.perfect);
    expect(facts.on(monday).completed, isFalse);
    clock = days[1];
    await reviews.setMode(ReviewKind.daily, true);
    await reviews.reflect(clock, 'Исторический отчёт');
    await workspace.finishDay(clock, clock);
    clock = days[3];
    await reviews.setMode(ReviewKind.daily, false);
    await reviews.setMode(ReviewKind.daily, true);
    await reviews.setMode(ReviewKind.daily, false);
    facts = await workspace.read();
    expect(
      facts.history.modes.where((event) => event.day == days[3]),
      hasLength(3),
    );
    expect(facts.on(days[1]).record?.reflection, 'Исторический отчёт');
    expect(facts.consistency(days[1]), (current: 1, best: 1));
    expect(
      [for (final day in days) facts.on(day).status(clock, monday)],
      [
        DayStatus.perfect,
        DayStatus.perfect,
        DayStatus.unconfirmed,
        DayStatus.perfect,
      ],
    );
    final week = facts.week(monday, clock);
    expect(
      (
        week.planned,
        week.completedTasks,
        week.perfectDays,
        week.reports,
        week.expectedReports,
      ),
      (4, 4, 3, 1, 2),
    );
    expect(facts.missedSinceLastReview(clock), isEmpty);
  });

  test(
    'Late cutoff is independent and feature modes gate reminder targets',
    () async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      var clock = DateTime(2026, 12, 13);
      final sunday = clock;
      final reviews = ReviewRepository(db, clock: () => clock);
      final tasks = TaskRepository(db);
      final workspace = ReviewWorkspace(tasks, TrackerRepository(db), reviews);
      await tasks.add(sunday, [const TaskDraft('Read')]);
      await reviews.observe(sunday);
      const schedule = ReviewSchedule({'review_late_cutoff': 75});
      var facts = await workspace.read();
      expect(
        schedule
            .due(DateTime(2026, 12, 13, 22), facts, planningDone: false)
            .keys,
        [ReviewReminder.weeklyPlanning],
      );
      await reviews.setMode(ReviewKind.daily, true);
      await reviews.setMode(ReviewKind.weekly, true);
      facts = await workspace.read();
      expect(
        schedule.previousDraft(DateTime(2026, 12, 14, 1, 14), facts),
        sunday,
      );
      expect(
        schedule.previousDraft(DateTime(2026, 12, 14, 1, 15), facts),
        isNull,
      );
      expect(
        schedule.due(DateTime(2026, 12, 14, 1), facts, planningDone: false),
        containsPair(ReviewReminder.daily, sunday),
      );
      clock = DateTime(2026, 12, 14);
      await reviews.setMode(ReviewKind.daily, false);
      facts = await workspace.read();
      expect(
        schedule.due(DateTime(2026, 12, 14, 1), facts, planningDone: false),
        isNot(contains(ReviewReminder.daily)),
      );
      expect(facts.history.enabled(ReviewKind.daily, sunday), isTrue);
    },
  );

  test(
    'v6 migration preserves legacy policy and turns features off at cutover',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'odin-review-policy-',
      );
      addTearDown(() => folder.delete(recursive: true));
      final file = File('${folder.path}/odin.sqlite');
      final db6 = _VersionSix(NativeDatabase(file));
      final today = DateTime.now();
      final yesterday = localDay(today, -1);
      final old = ReviewRepository(db6);
      await old.observe(yesterday);
      await old.reflect(yesterday, 'Saved');
      await old.completeDaily(yesterday);
      await db6.close();

      final db = OdinDatabase(NativeDatabase(file));
      addTearDown(db.close);
      final history = await ReviewRepository(db).read();
      expect(history.daily[yesterday]?.reflection, 'Saved');
      for (final kind in ReviewKind.values) {
        expect(history.enabled(kind, yesterday), isTrue);
        expect(history.enabled(kind, today), isFalse);
      }
    },
  );

  testWidgets(
    'Disabled reviews disappear from Today and recorded reports remain accessible in Calendar',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1080, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final today = DateTime(2026, 12, 9);
      final reviews = ReviewRepository(db, clock: () => localDay(today, -1));
      await reviews.reflect(localDay(today, -1), 'Existing reflection');
      await reviews.completeDaily(localDay(today, -1));
      await reviews.completeWeekly(localDay(today, -7));
      await DashboardLayout.save(db, [
        ...DashboardLayout.defaults(),
        (panel: DashboardPanel.dailyReview, width: PanelWidth.single),
      ]);
      await tester.pumpWidget(
        OdinApp(
          today: today,
          environment: Environment.production,
          tasks: TaskRepository(db),
          trackers: TrackerRepository(db),
          preferences: const {},
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Quick check-in'), findsNothing);
      expect(find.text('Daily review'), findsNothing);
      expect(find.text('Weekly review'), findsNothing);
      expect(find.text('Weekly planning'), findsNothing);
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Calendar'));
      await tap(find.byTooltip('Day actions'));
      expect(find.text('Weekly planning'), findsOneWidget);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      await tap(
        find.descendant(of: find.byType(Table), matching: find.text('8')),
      );
      await tap(find.byTooltip('Day actions'));
      await tap(find.text('Edit daily review'));
      expect(find.text('Existing reflection'), findsOneWidget);
      await tap(find.byTooltip('Back'));
      await tap(find.byTooltip('Day actions'));
      await tap(find.text('Weekly review history'));
      expect(find.text('Week recorded'), findsOneWidget);
      await tap(find.byTooltip('Back'));
      await tap(find.byTooltip('Settings'));
      await tap(find.widgetWithText(SwitchListTile, 'Daily Review'));
      await tap(find.text('Today').first);
      expect(find.text('Quick check-in'), findsOneWidget);
      expect(find.text('Weekly review'), findsNothing);
    },
  );
}
