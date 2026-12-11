import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/date_time.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/calendar/calendar_overview.dart';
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
            formatCalendarRange(localization, (start: start, end: dec(7))),
        ], expected[format.index]);
        expect(
          formatCalendarRange(localization, (start: dec(7), end: dec(7))),
          localization.formatCompactDate(dec(7)),
        );
      }
    },
  );

  testWidgets(
    'Period uses weighted task totals and elapsed daily obligations',
    (tester) async {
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
      Future<void> period(int start, int end) => tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [OdinDateDelegate(OdinDateFormat.dots)],
          home: Scaffold(
            body: CalendarPeriodOverview(
              stats,
              (start: dec(start), end: dec(end)),
              onClear: () {},
              compact: true,
            ),
          ),
        ),
      );

      await period(5, 6);
      expect(find.text('0 perfect days'), findsOneWidget);
      expect(find.text('83%'), findsOneWidget);
      expect(find.text('10 / 12 tasks completed'), findsOneWidget);
      expect(find.text('2 / 3'), findsOneWidget);
      expect(
        tester
            .widgetList<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .map((bar) => bar.value),
        [10 / 12, 2 / 3],
      );
      await period(5, 9);
      expect(find.text('3 of 5 days elapsed'), findsOneWidget);
      expect(find.text('10 / 12 tasks completed'), findsOneWidget);
      expect(find.text('2 / 5'), findsOneWidget);
      await period(8, 9);
      expect(find.text('Upcoming period'), findsOneWidget);
      expect(find.text('5 tasks planned'), findsOneWidget);
      expect(find.text('N/A'), findsNWidgets(2));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await period(1, 2);
      expect(find.text('0 / 0 tasks completed'), findsOneWidget);
      expect(find.text('N/A'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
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
      expect(find.text('Upcoming'), findsOneWidget);
      final freeze = find.byTooltip('End Streak Freeze');
      expect(find.text('Frozen'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('Calendar month')),
          matching: freeze,
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(ValueKey(('Calendar trackers', dec(11)))),
          matching: freeze,
        ),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Day actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select range'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply range'));
      await tester.pumpAndSettle();
      expect(find.text('Frozen'), findsOneWidget);
      expect(find.text('Period overview'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear date range'));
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
