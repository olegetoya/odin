import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/date_time.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/insights/statistics.dart';
import 'package:odin/features/reviews/review_repository.dart';
import 'package:odin/features/reviews/review_workspace.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

DateTime dec(int day) => DateTime(2026, 12, day);

void main() {
  test(
    'Formats ranges using every date preference and preserves year boundaries',
    () {
      final expected = [
        ['01–07.12.2026', '01.11–07.12.2026', '31.12.2025–07.12.2026'],
        ['01–07/12/2026', '01/11–07/12/2026', '31/12/2025–07/12/2026'],
        ['12/01–07/2026', '11/01–12/07/2026', '12/31/2025–12/07/2026'],
        ['2026-12-01–07', '2026-11-01–12-07', '2025-12-31–2026-12-07'],
        ['01–07 Dec 2026', '01 Nov–07 Dec 2026', '31 Dec 2025–07 Dec 2026'],
      ];
      for (final format in OdinDateFormat.values) {
        final localization = OdinDateLocalizations(format);
        final starts = [dec(1), DateTime(2026, 11), DateTime(2025, 12, 31)];
        expect([
          for (final start in starts)
            formatDateSpan(localization, (start: start, end: dec(7))),
        ], expected[format.index]);
        expect(
          formatDateSpan(localization, (start: dec(7), end: dec(7))),
          localization.formatCompactDate(dec(7)),
        );
      }
    },
  );

  test(
    'Statistics retains weighted task totals and elapsed daily obligations',
    () async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      var now = dec(5);
      final tasks = TaskRepository(db, clock: () => now);
      final trackers = TrackerRepository(db, clock: () => now);
      final workspace = ReviewWorkspace(tasks, trackers, ReviewRepository(db));
      for (final kind in [
        TrackerKind.daily,
        TrackerKind.daily,
        TrackerKind.weekly,
      ]) {
        await trackers.create(
          TrackerDraft(
            title: kind.name,
            kind: kind,
            icon: TrackerIcon.check,
            unit: TrackerUnit.unitless,
            start: kind == TrackerKind.daily ? dec(5) : dec(4),
          ),
        );
      }
      final [first, second, _] = (await trackers.read()).trackers;
      await trackers.setValue(first.id, dec(5), true);
      await trackers.scheduleFreeze(start: dec(6), through: dec(6));
      now = dec(7);
      await trackers.setValue(second.id, dec(6), true);
      await trackers.archive(first.id);
      for (final (day, count, done) in [
        (5, 2, 1),
        (6, 10, 9),
        (8, 3, 0),
        (9, 2, 0),
      ]) {
        await tasks.add(dec(day), [
          for (var i = 0; i < count; i++) TaskDraft('Task $i'),
        ]);
        for (final task in (await tasks.read()).on(dec(day)).take(done)) {
          await tasks.complete(task, true);
        }
      }
      final stats = Statistics(await workspace.read(), now);
      final totals = stats.totals((start: dec(5), end: dec(9)));
      expect(totals.tasks, (completed: 10, planned: 12));
      expect((totals.dailyDone, totals.dailyDue), (2, 5));
      final short = stats.totals((start: dec(5), end: dec(6)));
      expect((short.dailyDone, short.dailyDue), (2, 3));
    },
  );

  for (final finite in [false, true]) {
    testWidgets('Calendar shows only elapsed Freeze dates (finite: $finite)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      var today = dec(10);
      final tasks = TaskRepository(db, clock: () => today);
      final trackers = TrackerRepository(db, clock: () => today);
      await tasks.add(dec(11), [const TaskDraft('Future task')]);
      Future<void> render() async {
        await tester.pumpWidget(
          OdinApp(
            today: today,
            environment: Environment.production,
            tasks: tasks,
            trackers: trackers,
            preferences: const {},
            save: db.save,
          ),
        );
        await tester.pumpAndSettle();
      }

      Finder cell(int n) => find.byKey(ValueKey(('Calendar date', dec(n))));
      Finder icon(int n, IconData icon) =>
          find.descendant(of: cell(n), matching: find.byIcon(icon));
      Future<void> select(int n) async {
        await tester.tap(cell(n));
        await tester.pumpAndSettle();
      }

      await trackers.scheduleFreeze(
        start: today,
        through: finite ? dec(14) : null,
      );
      await render();
      await tester.tap(find.widgetWithText(ListTile, 'Calendar'));
      await tester.pumpAndSettle();
      expect(icon(10, Icons.ac_unit), findsOneWidget);
      expect(icon(11, Icons.ac_unit), findsNothing);
      expect(icon(11, Icons.circle), findsOneWidget);
      await select(11);
      expect(find.text('Future task'), findsOneWidget);
      expect(find.byTooltip('End Streak Freeze'), findsNothing);
      await tester.tap(find.byTooltip('Day actions'));
      await tester.pumpAndSettle();
      expect(find.text('Weekly planning'), findsOneWidget);
      await tester.tap(find.text('Select range'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply range'));
      await tester.pumpAndSettle();
      expect(find.text('Period overview'), findsNothing);
      await tester.tap(find.text('Today + 6 days'));
      await tester.pumpAndSettle();

      await trackers.endFreeze();
      await tester.pumpAndSettle();
      expect(icon(10, Icons.ac_unit), findsNothing);
      await trackers.scheduleFreeze(
        start: today,
        through: finite ? dec(14) : null,
      );
      await tester.pumpAndSettle();
      final rect = tester.getRect(cell(11));
      today = dec(11);
      await render();
      expect(tester.getRect(cell(11)), rect);
      expect(icon(10, Icons.ac_unit), findsOneWidget);
      expect(icon(11, Icons.ac_unit), findsOneWidget);
      expect(icon(12, Icons.ac_unit), findsNothing);
      await trackers.endFreeze();
      await tester.pumpAndSettle();
      expect(icon(10, Icons.ac_unit), findsOneWidget);
      expect(icon(11, Icons.ac_unit), findsNothing);
      expect(icon(11, Icons.circle), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }
}
