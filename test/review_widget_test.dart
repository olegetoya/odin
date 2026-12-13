import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/features/today/dashboard_layout.dart';
import 'package:odin/core/day.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/reviews/review_repository.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void size(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 760);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> showApp(
  WidgetTester tester,
  DateTime now,
  TaskRepository tasks,
  TrackerRepository trackers,
) async {
  await tester.pumpWidget(
    OdinApp(
      today: now,
      environment: Environment.production,
      tasks: tasks,
      trackers: trackers,
      preferences: const {},
      save: (_, _) async {},
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Yesterday review uses existing facts, keeps draft text and updates historical completion',
    (tester) async {
      size(tester);
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final now = DateTime(2026, 12, 8, 1);
      final yesterday = localDay(now, -1);
      final tasks = TaskRepository(db);
      final trackers = TrackerRepository(db, clock: () => now);
      final repository = ReviewRepository(db, clock: () => localDay(now, -5));
      await repository.setMode(ReviewKind.daily, true);
      await repository.setMode(ReviewKind.weekly, true);
      await DashboardLayout.save(db, [
        ...DashboardLayout.defaults(),
        (panel: DashboardPanel.weeklyReport, width: PanelWidth.single),
      ]);
      await repository.observe(yesterday);
      await tasks.add(yesterday, [const TaskDraft('Already done')]);
      await tasks.complete((await tasks.read()).on(yesterday).single, true);
      for (final (kind, title) in [
        (TrackerKind.daily, 'Read'),
        (TrackerKind.numeric, 'Water'),
      ]) {
        await trackers.create(
          TrackerDraft(
            title: title,
            kind: kind,
            icon: TrackerIcon.check,
            unit: kind.units.first,
            start: yesterday,
          ),
        );
      }
      final water = (await trackers.read()).trackers.last;
      await trackers.setValue(water.id, yesterday, 0);
      await showApp(tester, now, tasks, trackers);
      await tap(tester, find.text('Review yesterday'));
      expect(find.text('07.12.2026'), findsOneWidget);
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, 'Already done'),
            )
            .value,
        isTrue,
      );
      expect(find.text('1 / 2 tracker values entered'), findsOneWidget);

      final checkbox = find.byWidgetPredicate(
        (widget) =>
            widget is Checkbox && widget.semanticLabel == 'Complete Read',
      );
      await tap(tester, checkbox);

      final reflection = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'How did the day go? (optional)',
      );
      await tester.ensureVisible(reflection);
      await tester.enterText(reflection, 'A draft that survives navigation');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(
        (await repository.read()).daily[yesterday]?.reflection,
        'A draft that survives navigation',
      );

      await tap(tester, find.text('Review yesterday'));
      expect(
        tester.widget<TextField>(reflection).controller?.text,
        'A draft that survives navigation',
      );
      await tap(tester, find.text('Complete day'));
      expect(find.text('Day recorded'), findsOneWidget);
      expect(
        (await repository.read()).daily[yesterday]?.completedAt,
        isNotNull,
      );
      await tap(tester, find.byTooltip('Back'));
      expect(find.text('Review yesterday'), findsNothing);

      await tap(tester, find.text('Calendar'));
      await tap(
        tester,
        find.descendant(of: find.byType(Table), matching: find.text('7')),
      );
      expect(
        find.bySemanticsLabel(RegExp(r'07\.12\.2026.*Perfect day')),
        findsOneWidget,
      );
      await tap(tester, find.byTooltip('Day actions'));
      await tap(tester, find.text('Edit daily review'));
      await tap(tester, checkbox);
      await tap(tester, find.byTooltip('Back'));
      expect(
        find.bySemanticsLabel(RegExp(r'07\.12\.2026.*Partially completed')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Welcome back opens a missed day, supports check-in and links weekly planning',
    (tester) async {
      size(tester);
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final now = DateTime(2026, 12, 10, 12);
      final repository = ReviewRepository(db, clock: () => localDay(now, -5));
      await repository.setMode(ReviewKind.daily, true);
      await repository.setMode(ReviewKind.weekly, true);
      await DashboardLayout.save(db, [
        ...DashboardLayout.defaults(),
        (panel: DashboardPanel.weeklyReport, width: PanelWidth.single),
      ]);
      await repository.observe(localDay(now, -4));
      final tasks = TaskRepository(db);
      final trackers = TrackerRepository(db, clock: () => now);
      await showApp(tester, now, tasks, trackers);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Continue from today'), findsOneWidget);
      expect((await repository.read()).daily, isEmpty);
      await tap(tester, find.text('Review missed days'));
      await tap(tester, find.text('09.12.2026'));
      await tap(tester, find.byTooltip('Day actions'));
      await tap(tester, find.text('Quick check-in'));
      await tap(tester, find.text('Average'));
      final note = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Note (optional)',
      );
      await tester.enterText(note, 'Short note');
      await tap(tester, find.text('Close'));
      expect(
        (await repository.read()).daily[localDay(now, -1)]?.mood,
        ReviewMood.average,
      );
      expect(
        (await repository.read()).daily[localDay(now, -1)]?.note,
        'Short note',
      );
      expect(
        (await repository.read()).daily[localDay(now, -1)]?.completedAt,
        isNull,
      );
      await tap(tester, find.byTooltip('Day actions'));
      await tap(tester, find.text('Weekly planning'));
      expect(find.byType(ChoiceChip), findsNWidgets(7));
      for (final name in ['Plan one', 'Plan two']) {
        await tap(tester, find.byTooltip('Add task'));
        await tester.enterText(find.byType(TextField), name);
        await tap(tester, find.widgetWithText(FilledButton, 'Add task'));
      }
      final week = weekStart(now);
      expect((await tasks.read()).on(week).map((task) => task.title), [
        'Plan one',
        'Plan two',
      ]);
      expect(tester.takeException(), isNull);
    },
  );
}
