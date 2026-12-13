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
  testWidgets(
    'Appearance applies themes and commits custom colors only after confirmation',
    (tester) async {
      final saved = <String, int>{};
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      Future<void> start() async {
        await tester.pumpWidget(
          OdinApp(
            key: UniqueKey(),
            today: today,
            environment: Environment.development,
            tasks: TaskRepository(db),
            trackers: TrackerRepository(db),
            preferences: saved,
            save: (name, value) async => saved[name] = value,
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      OdinAppearance applied() => OdinAppearance.fromPreferences(saved);
      await start();
      await tap(find.byTooltip('Settings'));
      await tap(find.text('Sapphire'));
      await tap(find.text('Light'));
      expect(applied().accent, const Color(0xff245eaa));
      expect(
        Theme.of(tester.element(find.text('Light'))).brightness,
        Brightness.light,
      );

      await tap(find.text('Custom'));
      final field = find.byType(TextField);
      await tester.enterText(field, 'oops');
      await tester.pumpAndSettle();
      expect(find.text('Enter six hexadecimal digits'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Apply'))
            .onPressed,
        isNull,
      );
      await tester.enterText(field, '#FFFFFF');
      await tester.pumpAndSettle();
      expect(find.textContaining('Adjusted for readability:'), findsOneWidget);
      await tap(find.text('Do not adjust'));
      await tap(find.text('Apply'));
      expect(find.text('Apply anyway?'), findsOneWidget);
      await tap(find.text('Cancel').last);
      expect(tester.widget<TextField>(field).controller!.text, '#FFFFFF');
      expect(applied().preset, 1);
      await tap(find.text('Apply'));
      await tap(find.text('Apply').last);
      expect(applied().isCustom, isTrue);
      expect(applied().accent, Colors.white);
      expect(applied().doNotAdjust, isTrue);

      await tap(find.text('Emerald'));
      await start();
      await tap(find.byTooltip('Settings'));
      await tap(find.text('Custom'));
      expect(tester.widget<TextField>(field).controller!.text, '#FFFFFF');
      await tester.enterText(field, '#336699');
      await tap(find.text('Cancel'));
      expect(applied().preset, 0);
      expect(applied().custom, Colors.white);
    },
  );

  test(
    'Preset identity, custom extremes and legacy colors survive theme changes',
    () {
      const expectedDark = [
        0xff3fb950,
        0xff599df5,
        0xffb392f0,
        0xffed646e,
        0xffe6ad49,
        0xff68ced9,
        0xffef99bd,
        0xffb9c1ca,
      ];
      const expectedLight = [
        0xff247a3b,
        0xff245eaa,
        0xff7148b1,
        0xffb52e41,
        0xff8b5a0a,
        0xff006c78,
        0xffa23c70,
        0xff59636f,
      ];
      for (final (index, value) in expectedDark.indexed) {
        final dark = OdinAppearance.fromPreferences({'accent': value});
        expect(dark.preset, index);
        expect(dark.accent.toARGB32(), value);
        final light = dark.copyWith(palette: OdinPalette.light);
        expect(light.accent.toARGB32(), expectedLight[index]);
        expect(
          OdinAppearance.fromPreferences({appearancePreference: light.encoded})
              .preset,
          index,
        );
      }
      for (final palette in OdinPalette.values) {
        for (final raw in [
          Colors.black,
          Colors.white,
          const Color(0xffffff00),
          palette.raised,
        ]) {
          final adjusted = correctedAccent(raw, palette);
          expect(palette.minimumContrast(adjusted), greaterThanOrEqualTo(2));
          if (palette.minimumContrast(raw) >= 2) expect(adjusted, raw);
          final appearance = OdinAppearance.fromPreferences({
            'accent': raw.toARGB32(),
          }).copyWith(palette: palette, doNotAdjust: true);
          expect(appearance.accent, raw);
          expect(
            palette.minimumContrast(appearance.externalAccent),
            greaterThanOrEqualTo(4.5),
          );
          expect(
            contrast(accentForeground(raw), raw),
            greaterThanOrEqualTo(4.5),
          );
        }
      }
    },
  );
}
