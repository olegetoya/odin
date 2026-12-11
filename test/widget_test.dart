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
    'Direct add, stable ordering, history and delete Undo work through the UI',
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

      for (final name in ['First', 'Second']) {
        await tap(find.byTooltip('Add task'));
        await tester.enterText(find.byType(TextField), name);
        await tap(find.widgetWithText(FilledButton, 'Add task'));
      }
      expect(find.text('0 / 2'), findsOneWidget);
      await tap(find.text('Calendar'));
      expect(find.byTooltip('Hold and drag to reorder'), findsNothing);
      expect(find.byTooltip('Select tasks'), findsNothing);
      expect((await tasks.read()).on(today).first.title, 'First');

      final check = find.ancestor(
        of: find.text('Second'),
        matching: find.byType(ListTile),
      );
      await tap(find.descendant(of: check, matching: find.byType(Checkbox)));
      expect(
        tester.getTopLeft(find.text('First')).dy,
        lessThan(tester.getTopLeft(find.text('Second')).dy),
      );
      await tap(find.byTooltip('Day actions'));
      await tap(find.text('View daily review'));
      expect(find.text('Move unfinished tasks'), findsNothing);
      await tap(find.byTooltip('Back'));
      expect(find.text('1 / 2'), findsOneWidget);

      expect(find.text('1 / 2 tasks completed'), findsOneWidget);
      expect(find.text('Task history'), findsNothing);
      expect(find.text('Review pending'), findsNothing);
      expect(
        (await tasks.history(today)).map((event) => event.kind),
        containsAll(['add', 'completion']),
      );
      await tap(find.byTooltip('Next month'));
      expect(find.text('January 2027'), findsOneWidget);
      await tap(find.text('Go to today'));
      expect(find.text('1 / 2 tasks completed'), findsOneWidget);

      await tap(find.byTooltip('Actions for Second'));
      await tap(find.text('Delete'));
      expect(find.text('0 / 1 tasks completed'), findsOneWidget);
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
    expect(find.text('Task completion'), findsNothing);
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
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More settings').first);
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
