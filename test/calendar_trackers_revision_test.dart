import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/date_time.dart';
import 'package:odin/app/day_picker.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/day.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/calendar/calendar.dart';
import 'package:odin/features/insights/insights.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_dialogs.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/tasks/task_series.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_repository.dart';
import 'package:odin/features/trackers/tracker_row.dart';
import 'package:odin/features/trackers/tracker_time_control.dart';

DateTime dec(int day) => DateTime(2026, 12, day);

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test(
    'Automatic selection follows local midnight and manual seven days do not',
    () {
      final selection = CalendarSelection();
      final december = dec(29);
      expect(selection.span(december), (
        start: december,
        end: DateTime(2027, 1, 4),
      ));
      final spring = DateTime(2026, 3, 5);
      expect(selection.span(spring).end, DateTime(2026, 3, 11));
      final next = localDay(december, 1);
      selection.monthCursor = DateTime(2026, 8);
      selection.dayChanged(december);
      expect(selection.monthCursor, DateTime(2026, 8));
      expect(selection.span(next).start, next);
      selection.monthCursor = DateTime(2026, 12);
      selection.dayChanged(december);
      expect(selection.monthCursor, isNull);
      selection.select(dec(15), dec(9));
      selection.dayChanged(december);
      expect(selection.span(next), (start: dec(9), end: dec(15)));
      expect(selection.anchor(next), dec(15));
      selection.openDay(dec(15));
      expect(selection.span(next), (start: dec(15), end: dec(15)));
      selection.reset();
      expect(selection.span(next).start, next);
    },
  );

  testWidgets(
    'Agenda discloses complete groups and keeps the shared add button',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(393, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final tasks = TaskRepository(db, clock: () => dec(9));
      for (final n in [
        9,
        10,
        11,
        12,
        14,
        15,
        16,
        18,
        19,
        20,
        21,
        22,
        23,
        24,
        25,
      ]) {
        await tasks.add(dec(n), [
          TaskDraft('Agenda $n'),
          if (n == 16) const TaskDraft('Second in group seven'),
        ]);
      }
      await db.customStatement(
        'INSERT INTO analytics_preferences(name, value) VALUES (?, ?)',
        [
          'calendar.layout.android',
          '[{"panel":"overview"},{"panel":"trackers"}]',
        ],
      );
      await tester.pumpWidget(
        OdinApp(
          today: dec(9),
          environment: Environment.production,
          tasks: tasks,
          trackers: TrackerRepository(db),
          preferences: const {},
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();
      final add = find.byType(AddTaskButton);
      final todaySize = tester.getSize(add);
      await tap(tester, find.byType(NavigationDestination).at(1));
      expect(tester.getSize(add), todaySize);
      expect(todaySize.width, greaterThanOrEqualTo(44));
      expect(todaySize.height, greaterThanOrEqualTo(44));
      expect(find.text('Agenda 9'), findsOneWidget);
      expect(find.text('Agenda 16'), findsNothing);
      expect(find.text('Show more'), findsNothing);
      await tap(tester, find.byTooltip('Add task'));
      expect(find.text('Date range'), findsOneWidget);
      await tap(tester, find.text('Cancel'));

      final cell = find.byKey(ValueKey(('Calendar date', dec(29))));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tap(tester, cell);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(find.text('Second in group seven'), findsOneWidget);
      expect(find.text('Agenda 18'), findsNothing);
      await tap(tester, find.text('Show more'));
      expect(find.text('Agenda 24'), findsOneWidget);
      expect(find.text('Agenda 25'), findsNothing);
      await tasks.add(dec(18), [const TaskDraft('Added during disclosure')]);
      await tester.pumpAndSettle();
      expect(find.text('Added during disclosure'), findsOneWidget);
      expect(find.text('Agenda 25'), findsNothing);
      await tap(tester, find.text('Show less'));
      expect(find.text('Agenda 18'), findsNothing);
      expect(find.text('Second in group seven'), findsOneWidget);
      await tap(tester, find.byKey(ValueKey(('Calendar date', dec(18)))));
      expect(find.text('Agenda 16'), findsNothing);
      await tap(tester, find.byTooltip('Add task'));
      expect(find.text('Date range'), findsNothing);
      await tap(tester, find.text('Cancel'));
      expect(tester.takeException(), isNull);
    },
  );

  for (final format in OdinDateFormat.values) {
    testWidgets('Manual date mask supports ${format.label}', (tester) async {
      final numeric = format == OdinDateFormat.monthName
          ? OdinDateFormat.dots
          : format;
      final initial = DateTime(2024, 2, 28);
      final leap = DateTime(2024, 2, 29);
      DateTime? result;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: [OdinDateDelegate(format)],
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    result = await pickDay(context, initial, 'Pick date'),
                child: const Text('Open picker'),
              ),
            ),
          ),
        ),
      );
      await tap(tester, find.text('Open picker'));
      await tap(tester, find.text('Enter date'));
      final field = find.byKey(const ValueKey('manual-date-input'));
      final editor = tester.widget<TextField>(field).controller!;
      expect(
        tester.widget<TextField>(field).decoration!.labelText,
        numeric.label,
      );
      expect(editor.text, numeric.formatter.format(initial));
      expect(editor.selection.extentOffset, 0);
      editor.selection = TextSelection(
        baseOffset: 0,
        extentOffset: editor.text.length,
      );
      await tester.enterText(field, numeric.formatter.format(leap));
      await tester.pumpAndSettle();
      await tap(tester, find.text('Show calendar'));
      expect(
        tester
            .widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
            .initialDate,
        leap,
      );
      await tap(tester, find.text('OK'));
      expect(result, leap);
    });
  }

  testWidgets('Invalid date drafts cannot commit or displace digits', (
    tester,
  ) async {
    DateTime? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [OdinDateDelegate(OdinDateFormat.dots)],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await pickDay(
                context,
                DateTime(2025, 1, 31),
                'Pick date',
                latest: DateTime(2025, 4, 30),
                exclude: DateTime(2025, 4, 28),
              ),
              child: const Text('Open picker'),
            ),
          ),
        ),
      ),
    );
    await tap(tester, find.text('Open picker'));
    await tap(tester, find.text('Enter date'));
    final field = find.byKey(const ValueKey('manual-date-input'));
    final editor = tester.widget<TextField>(field).controller!;
    bool ok() =>
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'OK'))
            .onPressed !=
        null;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(editor.selection.extentOffset, 3);

    Future<void> digit(String value, int offset) async {
      editor.selection = TextSelection.collapsed(offset: offset);
      final text = editor.text;
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text.replaceRange(offset, offset, value),
          selection: TextSelection.collapsed(offset: offset + 1),
        ),
      );
      await tester.pumpAndSettle();
    }

    await digit('2', 4);
    expect(editor.text, '31.02.2025');
    expect(ok(), isFalse);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Pick date'), findsOneWidget);
    await tap(tester, find.text('Show calendar'));
    expect(ok(), isFalse);
    await tap(tester, find.text('Enter date'));
    expect(
      editor.text,
      '31.02.2025',
    ); // Original editor retained its last draft.
    final active = tester.widget<TextField>(field).controller!;
    for (final invalid in [
      '29.02.2025',
      '31.04.2025',
      '01.01.0000',
      '01.05.2025',
      '28.04.2025',
      '04/05/2025',
    ]) {
      await tester.enterText(field, invalid);
      await tester.pumpAndSettle();
      expect(active.text, '31.02.2025');
      expect(ok(), isFalse);
    }
    active.selection = const TextSelection.collapsed(offset: 3);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '3102.2025',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pumpAndSettle();
    expect(active.text, '3\u2013.02.2025');
    expect(ok(), isFalse);
    await tester.enterText(field, '30042025');
    await tester.pumpAndSettle();
    expect(active.text, '30.04.2025');
    expect(ok(), isTrue);
    await tap(tester, find.text('Cancel'));
    expect(result, isNull);
  });

  testWidgets('History edits the selected date and keeps a live snapshot', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(343, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var now = dec(1);
    final trackers = TrackerRepository(db, clock: () => now);
    for (final kind in TrackerKind.values) {
      await trackers.create(
        TrackerDraft(
          title: kind.name,
          kind: kind,
          icon: TrackerIcon.check,
          unit: kind.units.first,
          start: now,
          limit: kind.threshold ? 5 : null,
        ),
      );
    }
    final initial = await trackers.read();
    final duration = initial.trackers.singleWhere(
      (tracker) => tracker.kind == TrackerKind.duration,
    );
    final daily = initial.trackers.singleWhere(
      (tracker) => tracker.kind == TrackerKind.daily,
    );
    final counter = initial.trackers.singleWhere(
      (tracker) => tracker.kind == TrackerKind.counter,
    );
    final time = initial.trackers.singleWhere(
      (tracker) => tracker.kind == TrackerKind.time,
    );
    now = dec(3);
    await trackers.archive(counter.id);
    now = dec(7);
    await trackers.restore(counter.id);
    now = dec(20);
    await trackers.setValue(duration.id, dec(19), 0);
    await trackers.setValue(time.id, dec(19), 0);
    await trackers.startDuration(duration.id, now);
    await tester.pumpWidget(
      OdinApp(
        today: now,
        environment: Environment.production,
        tasks: TaskRepository(db, clock: () => now),
        trackers: trackers,
        preferences: const {},
        save: db.save,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final nav = find.byType(NavigationDestination);
    await tester.tap(nav.at(2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final datePicker = find.byTooltip('Go to date');
    final pickerPosition = tester.getCenter(datePicker);
    expect(find.byTooltip('Next day').hitTestable(), findsNothing);
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getCenter(datePicker), pickerPosition);
    expect(find.byTooltip('Next day').hitTestable(), findsOneWidget);
    expect(find.byType(TrackerRow), findsNWidgets(TrackerKind.values.length));
    final pastTime = tester.widget<TrackerTimeControl>(
      find.byType(TrackerTimeControl).first,
    );
    expect(pastTime.elapsed, isNull);
    final durationHolder = tester
        .widgetList<TrackerTimeControl>(find.byType(TrackerTimeControl))
        .singleWhere((holder) => holder.duration);
    expect(durationHolder.value, 0);
    expect(durationHolder.onSave, isNull);
    expect(find.byTooltip('Start stopwatch on Today'), findsOneWidget);

    await tap(tester, find.byTooltip('Manage daily'));
    await tap(tester, find.text('History'));
    final history = find.byType(AlertDialog);
    Finder historyRow(int day) =>
        find.descendant(of: history, matching: find.byKey(ValueKey(dec(day))));
    expect(historyRow(19), findsOneWidget);
    expect(historyRow(20), findsNothing);
    expect((await trackers.read()).entries[daily.id], isNull);
    await tap(
      tester,
      find.descendant(of: historyRow(18), matching: find.byType(Checkbox)),
    );
    expect((await trackers.read()).entries[daily.id]!.keys, [dec(18)]);
    expect(history, findsOneWidget);
    await trackers.setValue(daily.id, dec(18), false);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Checkbox>(
            find.descendant(
              of: historyRow(18),
              matching: find.byType(Checkbox),
            ),
          )
          .value,
      isFalse,
    );
    await tap(tester, find.byTooltip('Previous seven days'));
    expect(historyRow(12), findsOneWidget);
    expect(historyRow(18), findsNothing);
    await tap(
      tester,
      find.descendant(of: history, matching: find.byTooltip('Go to date')),
    );
    await tap(tester, find.text('Enter date'));
    await tester.enterText(
      find.byKey(const ValueKey('manual-date-input')),
      '05.12.2026',
    );
    await tap(tester, find.text('OK'));
    expect(historyRow(5), findsOneWidget);
    expect(historyRow(6), findsNothing);
    await tap(tester, find.text('Close'));
    expect(find.text('19.12.2026'), findsOneWidget);
    await tap(tester, find.byTooltip('Manage time'));
    await tap(tester, find.text('History'));
    await tap(
      tester,
      find.descendant(
        of: historyRow(19),
        matching: find.byType(TrackerTimeControl),
      ),
    );
    await tap(tester, find.text('Reset'));
    await tap(tester, find.text('Save'));
    expect((await trackers.read()).value(time, dec(19)), isNull);
    await tap(tester, find.text('Undo'));
    expect((await trackers.read()).value(time, dec(19)), 0);
    expect(historyRow(19), findsOneWidget);
    await tap(tester, find.text('Close'));

    await tap(tester, find.byTooltip('Settings'));
    await tap(tester, find.byTooltip('Back to Trackers'));
    expect(find.text('19.12.2026'), findsOneWidget);
    await tap(tester, find.byTooltip('Go to date'));
    await tap(tester, find.text('Enter date'));
    await tester.enterText(
      find.byKey(const ValueKey('manual-date-input')),
      '05.12.2026',
    );
    await tap(tester, find.text('OK'));
    expect(find.byTooltip('Manage counter'), findsNothing);
    expect(
      find.byType(TrackerRow),
      findsNWidgets(TrackerKind.values.length - 1),
    );
    await tap(tester, nav.at(3));
    tester.widget<InsightsPage>(find.byType(InsightsPage)).openTrackerDay!(
      dec(17),
    );
    await tester.pumpAndSettle();
    expect(find.text('17.12.2026'), findsOneWidget);
    await tap(tester, nav.at(1));
    await tester.tap(nav.at(2));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('20.12.2026'), findsOneWidget);
    expect(find.byTooltip('Next day').hitTestable(), findsNothing);
    expect((await trackers.read()).durationSessions[duration.id], isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Edit and delete share one width and preserve the chosen series scope',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final tasks = TaskRepository(db, clock: () => dec(9));
      await tasks.saveSeries(
        RepeatRule(RepeatPattern.daily, dec(8), count: 4),
        const TaskDraft('Series'),
      );
      await tester.pumpWidget(
        OdinApp(
          today: dec(9),
          environment: Environment.production,
          tasks: tasks,
          trackers: TrackerRepository(db),
          preferences: const {},
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      await tap(tester, find.text('Series'));
      expect(find.text('Only today'), findsOneWidget);
      expect(find.text('All upcoming tasks'), findsNothing);
      final width = tester.getSize(find.byType(Dialog)).width;
      await tap(tester, find.text('Cancel'));
      await tap(tester, find.byType(NavigationDestination).at(1));
      await tap(tester, find.byKey(ValueKey(('Calendar date', dec(10)))));
      await tap(tester, find.text('Series'));
      expect(find.text('All upcoming tasks'), findsOneWidget);
      expect(find.text('Only on Dec 10'), findsOneWidget);
      expect(tester.getSize(find.byType(Dialog)).width, width);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      await tap(tester, find.byTooltip('Actions for Series'));
      await tap(tester, find.text('Delete'));
      expect(find.text('Delete repeating task'), findsOneWidget);
      expect(tester.getSize(find.byType(Dialog)).width, width);
      await tap(tester, find.text('This and following tasks'));
      await tap(tester, find.text('Stop'));
      expect((await tasks.read()).on(dec(9)), hasLength(1));
      expect((await tasks.read()).on(dec(10)), isEmpty);
      await tap(tester, find.text('Undo'));
      expect((await tasks.read()).on(dec(10)), hasLength(1));
      await tap(tester, find.byKey(ValueKey(('Calendar date', dec(8)))));
      await tap(tester, find.text('Series'));
      expect(find.text('Edit repeating task'), findsNothing);
      expect(find.text('Save'), findsOneWidget);
    },
  );
}
