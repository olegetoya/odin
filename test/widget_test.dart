import 'package:flutter/gestures.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/app/obsidian.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/reviews/review_repository.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

void main() {
  final today = DateTime(2026, 12, 7);
  for (final mobile in [true, false]) {
    testWidgets(
      'Navigate and synchronize a SQLite task on ${mobile ? 'phone' : 'desktop'}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = mobile
            ? const Size(390, 844)
            : const Size(1280, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final db = OdinDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final tasks = TaskRepository(db);
        await tasks.add(today, [const TaskDraft('Outline the next project')]);
        await tester.pumpWidget(
          OdinApp(
            environment: Environment.development,
            today: today,
            tasks: tasks,
            trackers: TrackerRepository(db),
            preferences: const {},
            save: (_, _) async {},
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byType(NavigationBar),
          mobile ? findsOneWidget : findsNothing,
        );
        await tester.ensureVisible(find.byType(Checkbox));
        await tester.tap(find.byType(Checkbox));
        await tester.pumpAndSettle();
        expect((await tasks.read()).on(today).single.done, isTrue);
        await tester.tap(find.text('Calendar').last);
        await tester.pumpAndSettle();
        expect(find.text('December 2026'), findsOneWidget);
        expect(find.text('1 / 1 tasks completed'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'Quick add, reorder, transfer, history and Undo work through the UI',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 1000);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final tasks = TaskRepository(db);
      await ReviewRepository(
        db,
        clock: () => today,
      ).setMode(ReviewKind.daily, true);
      await tester.pumpWidget(
        OdinApp(
          today: today,
          environment: Environment.production,
          tasks: tasks,
          trackers: TrackerRepository(db),
          preferences: const {},
          save: (_, _) async {},
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip('Task actions'));
      await tap(find.text('Quick add'));
      await tester.enterText(find.byType(TextField), 'First\n  \nSecond');
      await tester.pump();
      await tap(find.text('Add tasks'));
      expect(find.text('0 / 2'), findsOneWidget);
      expect(find.text('Tasks added'), findsOneWidget);
      expect(find.byTooltip('Hold and drag to reorder'), findsNothing);
      await tap(find.text('Calendar'));
      final secondHandle = find.byTooltip('Hold and drag to reorder').last;
      await tester.ensureVisible(secondHandle);
      await tester.pumpAndSettle();
      final start = tester.getCenter(secondHandle);
      final target = tester.getCenter(
        find.byTooltip('Hold and drag to reorder').first,
      );
      final gesture = await tester.startGesture(start);
      await tester.pump(kLongPressTimeout);
      await tester.pump();
      await gesture.moveBy(target - start + const Offset(0, 10));
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
      expect((await tasks.read()).on(today).first.title, 'Second');

      final check = find.ancestor(
        of: find.text('Second'),
        matching: find.byType(ListTile),
      );
      await tap(find.descendant(of: check, matching: find.byType(Checkbox)));
      expect(find.text('Tasks added'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('First')).dy,
        lessThan(tester.getTopLeft(find.text('Second')).dy),
      );
      await tap(find.byTooltip('Day actions'));
      await tap(find.text('View daily review'));
      await tap(find.text('Move unfinished tasks'));
      await tap(find.text('OK'));
      expect(
        (await tasks.read()).on(DateTime(2026, 12, 8)).single.title,
        'First',
      );
      await tap(find.byTooltip('Back'));
      expect(find.text('1 / 2'), findsOneWidget);

      expect(find.text('1 / 2 tasks completed'), findsOneWidget);
      await tap(find.text('Task history'));
      expect(find.textContaining('Moved to'), findsWidgets);
      await tap(find.text('Close'));
      await tap(find.byTooltip('Next month'));
      expect(find.text('January 2027'), findsOneWidget);
      await tap(find.text('Go to today'));
      expect(find.text('1 / 2 tasks completed'), findsOneWidget);

      await tap(find.text('Undo'));
      expect((await tasks.read()).on(DateTime(2026, 12, 8)), isEmpty);
      await tap(find.byTooltip('Task actions'));
      await tap(find.text('Select tasks'));
      await tap(find.text('Select all'));
      await tap(find.text('Delete selected'));
      expect(find.text('0 / 0 tasks completed'), findsOneWidget);
      await tap(find.text('Undo'));
      expect(find.text('1 / 2 tasks completed'), findsOneWidget);
    },
  );

  testWidgets('Production opens with an empty plan', (tester) async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(
      OdinApp(
        today: today,
        environment: Environment.production,
        tasks: TaskRepository(db),
        trackers: TrackerRepository(db),
        preferences: const {},
        save: (_, _) async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Development workspace'), findsNothing);
    expect(find.text('No tasks planned.'), findsOneWidget);
    expect(find.text('N/A'), findsNWidgets(2));
  });
  testWidgets('Settings validates HEX and saves the chosen accent', (
    tester,
  ) async {
    final saved = <String, int>{};
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(
      OdinApp(
        today: today,
        environment: Environment.development,
        tasks: TaskRepository(db),
        trackers: TrackerRepository(db),
        preferences: const {},
        save: (name, value) async {
          saved[name] = value;
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    await tester.enterText(field, 'oops');
    await tester.tap(find.byTooltip('Apply color'));
    await tester.pumpAndSettle();
    expect(find.text('Enter six hexadecimal digits'), findsOneWidget);
    expect(saved, isEmpty);
    await tester.enterText(field, '#336699');
    await tester.tap(find.byTooltip('Apply color'));
    await tester.pumpAndSettle();
    expect(saved['accent'], 0xff336699);
    expect(find.text('Enter six hexadecimal digits'), findsNothing);
  });
  test('Every preset and black remain readable on raised surfaces', () {
    for (final argb in [...accents.values, 0xff000000]) {
      final color = readableAccent(Color(argb));
      expect(
        (color.computeLuminance() + .05) / (raised.computeLuminance() + .05),
        greaterThanOrEqualTo(4.5),
      );
    }
  });
}
