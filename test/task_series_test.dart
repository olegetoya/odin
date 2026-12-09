import 'package:flutter/gestures.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/core/day.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/schedule_conflicts.dart';
import 'package:odin/features/tasks/repeat_editor.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_dialogs.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/tasks/task_series.dart';

void main() {
  final start = DateTime(2026, 12, 31);
  DateTime day(int offset) => localDay(start, offset);
  List<int> offsets(RepeatRule rule, int n) => [
    for (var i = 0; i < n; i++)
      if (rule.occurs(day(i))) i,
  ];

  test(
    'Repeat rules use calendar days and ordinal occurrences across years',
    () {
      expect(offsets(RepeatRule(RepeatPattern.daily, start, count: 3), 7), [
        0,
        1,
        2,
      ]);
      expect(offsets(RepeatRule(RepeatPattern.range, start, end: day(2)), 7), [
        0,
        1,
        2,
      ]);
      expect(
        offsets(RepeatRule(RepeatPattern.interval, start, interval: 3), 8),
        [0, 3, 6],
      );
      expect(
        offsets(RepeatRule(RepeatPattern.cycle, start, active: 2, off: 2), 8),
        [0, 1, 4, 5],
      );
      final weekly = RepeatRule(
        RepeatPattern.weekly,
        start,
        weekdays: 17,
        count: 3,
      );
      expect(offsets(weekly, 14), [1, 4, 8]);
      expect(weekly.last, day(8));
      expect(weekly.next(day(2)), day(4));
      expect(RepeatRule(RepeatPattern.weekly, start).valid, isFalse);
    },
  );

  test('Occurrences project once, exceptions stay fixed and splitting keeps previous facts', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var now = day(0);
    final repo = TaskRepository(db, clock: () => now);
    final rule = RepeatRule(RepeatPattern.daily, start, count: 6);
    await repo.saveSeries(rule, const TaskDraft('Original'));
    var plan = await repo.read();
    final series = plan.series.single;
    expect(plan.between(day(0), day(7)).length, 6);
    expect(await db.customSelect('SELECT * FROM tasks').get(), isEmpty);
    final first = plan.on(day(0)).single;
    await repo.complete(first, true);
    final second = plan.on(day(1)).single;
    await repo.delete(day(1), {second.id});
    now = day(2);
    plan = await repo.read();
    final today = plan.on(now).single;
    await repo.complete(today, true);
    await repo.saveSeries(
      rule,
      const TaskDraft('Updated'),
      seriesId: series.id,
      effective: now,
    );
    plan = await repo.read();
    expect(plan.on(day(0)).single.title, 'Original');
    expect(plan.on(day(1)), isEmpty);
    expect(plan.on(day(2)).single.id, today.id);
    expect(plan.on(day(2)).single.title, 'Original');
    expect(plan.on(day(3)).single.id, series.occurrenceId(day(3)));
    expect(plan.on(day(3)).single.title, 'Updated');
    expect(plan.on(day(6)), isEmpty);
    final operation = await repo.saveSeries(
      null,
      null,
      seriesId: series.id,
      effective: now,
    );
    expect((await repo.read()).on(day(3)), isEmpty);
    expect((await repo.read()).on(day(2)).single.done, isTrue);
    expect(await repo.undo(operation!), isTrue);
    expect((await repo.read()).on(day(3)).single.title, 'Updated');
  });

  test(
    'Conflict exclusions are stored and an open series checks a 30-day window',
    () async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TaskRepository(db, clock: () => start);
      const draft = TaskDraft('Repeated', startMinute: 540, endMinute: 660);
      await repo.saveScheduled(
        day(2),
        const TaskDraft('Blocking', startMinute: 600),
      );
      await repo.saveScheduled(
        day(31),
        const TaskDraft('Later', startMinute: 600),
      );
      final rule = RepeatRule(RepeatPattern.daily, start);
      ScheduleBatchWarning? warning;
      try {
        await repo.saveSeries(rule, draft);
      } on ScheduleBatchWarning catch (error) {
        warning = error;
      }
      expect(warning?.checkedThrough, day(29));
      expect(warning?.conflicts.single.proposed, day(2));
      expect((await repo.read()).series, isEmpty);
      await repo.saveSeries(rule, draft, skipped: {day(2)});
      final plan = await repo.read();
      expect(plan.on(day(2)).single.title, 'Blocking');
      expect(plan.on(day(31)), hasLength(2));
      expect(plan.on(day(2000)).single.seriesId, plan.series.single.id);
    },
  );

  test('Undo leaves newer edits to a projected occurrence intact', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskRepository(db, clock: () => start);
    final original = RepeatRule(RepeatPattern.daily, start, end: day(1));
    await repo.saveSeries(original, const TaskDraft('Original'));
    final series = (await repo.read()).series.single;
    final update = await repo.saveSeries(
      RepeatRule(RepeatPattern.daily, start, end: day(4)),
      const TaskDraft('Expanded'),
      seriesId: series.id,
      effective: start,
    );
    final replacement = (await repo.read()).on(day(3)).single;
    await repo.complete(replacement, true);
    expect(await repo.undo(update!), isFalse);
    final facts = await repo.read();
    expect(facts.on(day(3)).single.done, isTrue);
    expect(facts.on(day(4)).single.title, 'Expanded');
  });

  testWidgets(
    'Repeat editor applies a finite cycle while keeping the task draft',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TaskRepository(db, clock: () => start);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) =>
                  AddTaskButton(() => showTaskEditor(context, repo, start)),
            ),
          ),
        ),
      );
      Future<void> tap(Finder item) async {
        await tester.ensureVisible(item);
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip('Add task'));
      final title = find.widgetWithText(TextFormField, 'Task name');
      await tester.enterText(title, 'Cycle');
      await tap(find.text('Repeat'));
      await tap(find.text('Custom cycle'));
      expect(find.text('Schedule preview'), findsOneWidget);
      await tap(find.widgetWithText(FilledButton, 'Apply'));
      expect(find.text('2 active / 2 off'), findsOneWidget);
      expect(find.text('Cycle'), findsOneWidget);
      await tap(find.widgetWithText(FilledButton, 'Add repeating task'));
      final plan = await repo.read();
      expect(plan.on(day(0)).single.title, 'Cycle');
      expect(plan.on(day(2)), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Date range repeat preview accepts a reverse drag', (
    tester,
  ) async {
    RepeatRule? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selected = (await pickRepeatRule(
                  context,
                  DateTime(2026, 12, 9),
                ))?.rule;
              },
              child: const Text('Repeat'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(Finder item) async {
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Repeat'));
    await tap(find.text('Date range'));
    Finder dayCell(String label) =>
        find.descendant(of: find.byType(Table), matching: find.text(label));
    final from = dayCell('12');
    await tester.ensureVisible(from);
    final mouse = await tester.startGesture(
      tester.getCenter(from),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveTo(tester.getCenter(dayCell('11')));
    await tester.pump();
    await mouse.moveTo(tester.getCenter(dayCell('10')));
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    await tap(find.widgetWithText(FilledButton, 'Apply'));
    expect(selected?.start, DateTime(2026, 12, 10));
    expect(selected?.end, DateTime(2026, 12, 12));
    expect(selected?.total, 3);
    expect(tester.takeException(), isNull);
  });
  for (final pattern in RepeatPattern.values) {
    test('Undo new ${pattern.label} leaves other records intact', () async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TaskRepository(db, clock: () => start);
      final rule = RepeatRule(
        pattern,
        start,
        weekdays: 127,
        end: pattern == RepeatPattern.range ? day(1) : null,
      );
      await repo.saveScheduled(start, const TaskDraft('Keep'));
      final operation = await repo.saveSeries(
        rule,
        const TaskDraft('Same title'),
      );
      await repo.saveSeries(rule, const TaskDraft('Same title'));
      expect(await repo.undo(operation!), isTrue);
      final facts = await repo.read();
      expect(facts.on(start).map((task) => task.title), ['Keep', 'Same title']);
      expect(facts.series.where((item) => !item.deleted), hasLength(1));
    });
  }

  test(
    'Virtual ties follow creation and completion moves only the chosen task',
    () async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TaskRepository(db, clock: () => start);
      await repo.add(start, [
        const TaskDraft('Untimed'),
        const TaskDraft('Nine', startMinute: 540),
        const TaskDraft('Earlier', startMinute: 480),
      ]);
      final rule = RepeatRule(RepeatPattern.daily, start);
      await repo.saveSeries(
        rule,
        const TaskDraft('First', startMinute: 540),
        accepted: {
          for (final task in (await repo.read()).on(start))
            if (task.startMinute == 540)
              (
                proposed: start,
                existing: (
                  taskId: task.id,
                  title: task.title,
                  day: start,
                  start: 540,
                  end: null,
                  nextDay: false,
                  minutes: null,
                ),
              ),
        },
      );
      await repo.saveSeries(rule, const TaskDraft('Second'));
      final facts = await repo.read();
      expect(displayTasks(facts.on(start)).map((task) => task.title), [
        'Earlier',
        'Nine',
        'First',
        'Untimed',
        'Second',
      ]);
      await repo.complete(
        facts.on(start).firstWhere((task) => task.title == 'Nine'),
        true,
      );
      expect(
        displayTasks((await repo.read()).on(start)).map((task) => task.title),
        ['Earlier', 'First', 'Untimed', 'Second', 'Nine'],
      );
    },
  );
  for (final pattern in [
    null,
    RepeatPattern.daily,
    RepeatPattern.weekly,
    RepeatPattern.interval,
    RepeatPattern.cycle,
  ]) {
    testWidgets(
      'Calendar selection does not bound ${pattern?.label ?? 'Never'}',
      (tester) async {
        final anchor = DateTime(2026, 12, 14);
        final db = OdinDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final repo = TaskRepository(db, clock: () => anchor);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => AddTaskButton(
                  () => showTaskEditor(
                    context,
                    repo,
                    DateTime(2026, 12, 20),
                    range: (start: anchor, end: DateTime(2026, 12, 20)),
                  ),
                ),
              ),
            ),
          ),
        );
        Future<void> tap(Finder item) async {
          await tester.ensureVisible(item);
          await tester.tap(item);
          await tester.pumpAndSettle();
        }

        await tap(find.byTooltip('Add task'));
        expect(
          find.widgetWithText(FilledButton, 'Add 7 tasks'),
          findsOneWidget,
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Task name'),
          'Plan',
        );
        await tap(find.text('Repeat'));
        await tap(find.text(pattern?.label ?? 'Never').last);
        if (pattern != null) {
          await tap(find.widgetWithText(FilledButton, 'Apply'));
        }
        await tap(
          find.widgetWithText(
            FilledButton,
            pattern == null ? 'Add task' : 'Add repeating task',
          ),
        );
        final facts = await repo.read();
        expect(facts.on(anchor).single.title, 'Plan');
        if (pattern == null) {
          expect(facts.series, isEmpty);
          expect(find.text('Undo'), findsNothing);
        } else {
          expect(facts.series.single.rule.end, isNull);
          expect(
            facts.between(DateTime(2026, 12, 21), DateTime(2026, 12, 31)),
            isNotEmpty,
          );
          await tap(find.text('Undo'));
          expect((await repo.read()).on(anchor), isEmpty);
        }
      },
    );
  }
}
