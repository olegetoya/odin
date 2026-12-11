import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/features/calendar/range_picker.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/schedule_conflicts.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

DateTime date(int day) => DateTime(2026, 12, day);
Finder cell(int day) => find.byKey(ValueKey(('Calendar date', date(day))));

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<TaskRepository> launch(WidgetTester tester, Size size) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = OdinDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final repo = TaskRepository(db, clock: () => date(9));
  await tester.pumpWidget(
    OdinApp(
      today: date(9),
      environment: Environment.production,
      tasks: repo,
      trackers: TrackerRepository(db, clock: () => date(9)),
      preferences: const {},
      save: db.save,
    ),
  );
  await tester.pumpAndSettle();
  await tap(tester, find.text('Calendar'));
  return repo;
}

void main() {
  testWidgets(
    'Windows range supports Shift, reverse dragging, month navigation and Escape',
    (tester) async {
      await launch(tester, const Size(1100, 900));
      Rect overviewBounds(String mode) =>
          tester.getRect(find.byKey(ValueKey('Calendar $mode summary')));
      Rect overviewMetric(String label) => tester.getRect(find.text(label));
      final dayOverview = overviewBounds('day');
      final taskMetric = overviewMetric('Task completion');
      final habitMetric = overviewMetric('Daily habits');
      final initialRect = tester.getRect(cell(12));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tap(tester, cell(12));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(find.textContaining('4 days selected'), findsOneWidget);
      expect(tester.getRect(cell(12)), initialRect);
      expect(overviewBounds('period'), dayOverview);
      final rangeTasks = overviewMetric('Task completion');
      final rangeHabits = overviewMetric('Daily habits');
      expect(rangeTasks.left, taskMetric.left);
      expect(rangeTasks.size, taskMetric.size);
      expect(rangeHabits.left, habitMetric.left);
      expect(
        rangeHabits.top - rangeTasks.top,
        habitMetric.top - taskMetric.top,
      );
      expect(find.text('1 of 4 days elapsed'), findsOneWidget);
      for (final label in ['View details', 'Results so far', 'Upcoming plan']) {
        expect(find.text(label), findsNothing);
      }
      final mouse = await tester.startGesture(
        tester.getCenter(cell(18)),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveTo(tester.getCenter(cell(17)));
      await tester.pump();
      expect(tester.getRect(cell(12)), initialRect);
      await mouse.moveTo(tester.getCenter(cell(15)));
      await tester.pump();
      await mouse.up();
      await tester.pumpAndSettle();
      expect(find.textContaining('4 days selected'), findsOneWidget);
      expect(find.text('Results so far'), findsNothing);
      expect(find.text('Upcoming period'), findsOneWidget);
      expect(find.text('0 tasks planned'), findsOneWidget);
      expect(tester.getRect(cell(12)), initialRect);
      await tap(tester, find.byTooltip('Clear date range'));
      expect(tester.getRect(cell(12)), initialRect);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tap(tester, cell(12));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tap(tester, find.byTooltip('Next month'));
      expect(find.text('January 2027'), findsOneWidget);
      expect(find.textContaining('4 days selected'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Day overview'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'Android long press and tap create and undo a dated series in place',
    (tester) async {
      final repo = await launch(tester, const Size(390, 844));
      final bounds = tester.getRect(cell(12));
      final initial = bounds.center;
      final finger = await tester.startGesture(initial);
      await tester.pump(const Duration(milliseconds: 650));
      expect(tester.getRect(cell(12)), bounds);
      await finger.moveBy(const Offset(2, 0));
      await finger.up();
      await tester.pumpAndSettle();
      await tester.tap(cell(14));
      await tester.pumpAndSettle();
      expect(tester.getRect(cell(12)), bounds);
      expect(find.textContaining('3 days selected'), findsOneWidget);
      await tap(tester, find.byTooltip('Add task'));
      expect(find.text('Date range'), findsOneWidget);
      expect(find.text('Date'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Task name'),
        'РџР»Р°РЅ рџљЂ',
      );
      await tap(tester, find.widgetWithText(FilledButton, 'Add 3 tasks'));
      final plan = await repo.read();
      final planned = [
        for (final day in [12, 13, 14]) plan.on(date(day)).single,
      ];
      expect(planned.map((task) => task.id).toSet(), hasLength(3));
      expect(
        planned.every((task) => task.seriesId != null && !task.done),
        isTrue,
      );
      expect(
        find.byKey(const ValueKey('Calendar period summary')),
        findsOneWidget,
      );
      await tap(tester, find.text('Undo'));
      expect((await repo.read()).between(date(12), date(14)), isEmpty);
      expect(find.textContaining('3 days selected'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Calendar retains a range through resizing and resets through navigation',
    (tester) async {
      await launch(tester, const Size(1100, 900));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tap(tester, cell(12));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.binding.setSurfaceSize(const Size(700, 900));
      await tester.pumpAndSettle();
      expect(find.textContaining('4 days selected'), findsOneWidget);
      await tap(tester, find.byTooltip('Next month'));
      expect(find.text('January 2027'), findsOneWidget);
      await tap(tester, find.text('Today').hitTestable().last);
      await tap(tester, find.byKey(ValueKey(date(7))));
      expect(
        find.byKey(const ValueKey('Calendar day summary')),
        findsOneWidget,
      );
      expect(find.text('Monday'), findsOneWidget);
      await tap(tester, find.text('Trackers').hitTestable().first);
      await tap(tester, find.text('Calendar').hitTestable().last);
      expect(find.text('Wednesday'), findsOneWidget);
      expect(find.textContaining('days selected'), findsNothing);
      expect(find.text('December 2026'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'Mouse dwell crosses December, January and February in one gesture',
    (tester) async {
      await launch(tester, const Size(1100, 900));
      final region = find.byType(RangeGestureRegion);
      final box = tester.getRect(region);
      final edge = Offset(box.right - 4, box.top + 75);
      final mouse = await tester.startGesture(
        tester.getCenter(cell(28)),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveTo(edge);
      await tester.pump(const Duration(milliseconds: 490));
      expect(find.text('December 2026'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('January 2027'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('February 2027'), findsOneWidget);
      final february = find.byKey(
        ValueKey(('Calendar date', DateTime(2027, 2, 4))),
      );
      await mouse.moveTo(tester.getCenter(february));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(find.text('39 days selected'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('February 2027'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('Touch dwell cancels cleanly and arrows keep a pending anchor', (
    tester,
  ) async {
    await launch(tester, const Size(343, 844));
    final region = find.byType(RangeGestureRegion);
    final box = tester.getRect(region);
    final december = tester.getCenter(cell(9));
    final finger = await tester.startGesture(december);
    await tester.pump(const Duration(milliseconds: 600));
    await finger.moveTo(Offset(box.left + 5, box.top + 65));
    await tester.pump(const Duration(milliseconds: 510));
    expect(find.text('November 2026'), findsOneWidget);
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('Day overview'), findsOneWidget);

    final start = await tester.startGesture(tester.getCenter(cell(31)));
    await tester.pump(const Duration(milliseconds: 600));
    await start.up();
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Next month'));
    await tap(
      tester,
      find.byKey(ValueKey(('Calendar date', DateTime(2027, 1, 2)))),
    );
    expect(find.text('3 days selected'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  test('Range clashes with a completed overnight task and persists only accepted dates', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskRepository(db, clock: () => date(9));
    await repo.saveScheduled(
      date(11),
      const TaskDraft(
        'Night',
        startMinute: 1380,
        endMinute: 100,
        endsNextDay: true,
      ),
    );
    await repo.complete((await repo.read()).on(date(11)).single, true);
    final span = (start: date(12), end: date(15));
    const draft = TaskDraft('Morning', startMinute: 80, endMinute: 140);
    await expectLater(
      repo.saveSpan(span, draft),
      throwsA(
        isA<ScheduleBatchWarning>().having(
          (error) => error.conflicts.single.proposed,
          'conflicting date',
          date(12),
        ),
      ),
    );
    expect((await repo.read()).between(span.start, span.end), isEmpty);
    final transaction = await repo.saveSpan(span, draft, skipped: {date(12)});
    expect((await repo.read()).between(span.start, span.end).length, 3);
    expect(await repo.undo(transaction!), isTrue);
    var cancelled = false;
    await expectLater(
      repo.saveSpan(
        (start: date(14), end: DateTime(2028, 1, 1)),
        draft,
        cancelled: () => cancelled,
        progress: (_) => cancelled = true,
      ),
      throwsA(isA<ScheduleCheckCancelled>()),
    );
    expect((await repo.read()).between(span.start, span.end), isEmpty);
  });
}
