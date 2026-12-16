import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/app/obsidian.dart';
import 'package:odin/features/calendar/calendar.dart';
import 'package:odin/features/calendar/range_picker.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/schedule_conflicts.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/tasks/task_panel.dart';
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

CalendarSelection get selection =>
    (find.byType(CalendarPage).evaluate().single.widget as CalendarPage)
        .selection;

void expectSpan(DateTime start, DateTime end) =>
    expect(selection.span(date(9)), (start: start, end: end));

void main() {
  testWidgets('Calendar task dividers use dark theme contrast across accents', (
    tester,
  ) async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = date(9);
    final repo = TaskRepository(db, clock: () => day);
    await repo.add(day, [const TaskDraft('First'), const TaskDraft('Second')]);
    await repo.add(date(10), [const TaskDraft('Tomorrow')]);
    final plan = await repo.read();
    for (final accent in [const Color(0xff53d5e6), const Color(0xffd0d0d0)]) {
      for (final dark in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: obsidian(
              accent,
              false,
              palette: dark ? OdinPalette.dark : OdinPalette.light,
            ),
            home: Scaffold(
              body: TaskPanel(
                day,
                const [],
                TaskActions(repo),
                plan: plan,
                agenda: (start: day, end: date(10)),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final dividers = find.byType(Divider);
        expect(dividers, findsNWidgets(dark ? 2 : 1));
        for (final divider in tester.widgetList<Divider>(dividers)) {
          final context = tester.element(dividers.first);
          if (dark) {
            expect(
              divider.color!.computeLuminance(),
              greaterThan(context.odin.border.computeLuminance()),
            );
          } else {
            expect(divider.color, isNull);
          }
        }
      }
    }
  });

  testWidgets(
    'Windows range supports Shift, reverse dragging, month navigation and Escape',
    (tester) async {
      await launch(tester, const Size(1100, 900));
      final initialRect = tester.getRect(cell(12));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tap(tester, cell(12));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expectSpan(date(9), date(12));
      expect(tester.getRect(cell(12)), initialRect);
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
      expectSpan(date(15), date(18));
      expect(selection.anchor(date(9)), date(18));
      expect(tester.getRect(cell(12)), initialRect);
      await tap(tester, find.text('Today + 6 days'));
      expect(tester.getRect(cell(12)), initialRect);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tap(tester, cell(12));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tap(tester, find.byTooltip('Next month'));
      expect(find.text('January 2027'), findsOneWidget);
      expectSpan(date(9), date(12));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expectSpan(date(9), date(15));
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
      expectSpan(date(12), date(14));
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
      expectSpan(date(12), date(14));
      await tap(tester, find.text('Undo'));
      expect((await repo.read()).between(date(12), date(14)), isEmpty);
      expectSpan(date(12), date(14));
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Calendar retains a range through resizing and ordinary navigation, with explicit link override',
    (tester) async {
      await launch(tester, const Size(1100, 900));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tap(tester, cell(12));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.binding.setSurfaceSize(const Size(700, 900));
      await tester.pumpAndSettle();
      expectSpan(date(9), date(12));
      await tap(tester, find.byTooltip('Next month'));
      expect(find.text('January 2027'), findsOneWidget);
      await tap(tester, find.text('Trackers').hitTestable().first);
      await tap(tester, find.text('Calendar').hitTestable().last);
      expectSpan(date(9), date(12));
      expect(find.text('January 2027'), findsOneWidget);
      await tap(tester, find.text('Statistics').hitTestable().last);
      await tap(tester, find.byKey(ValueKey(date(9))));
      expectSpan(date(9), date(9));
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
      expectSpan(date(28), DateTime(2027, 2, 4));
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
    expectSpan(date(9), date(15));

    final start = await tester.startGesture(tester.getCenter(cell(31)));
    await tester.pump(const Duration(milliseconds: 600));
    await start.up();
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Next month'));
    await tap(
      tester,
      find.byKey(ValueKey(('Calendar date', DateTime(2027, 1, 2)))),
    );
    expectSpan(date(31), DateTime(2027, 1, 2));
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
