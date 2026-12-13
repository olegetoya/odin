import 'dart:ui' show PointerDeviceKind;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/completion_checkbox.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/app/obsidian.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/reviews/review_repository.dart';
import 'package:odin/features/settings/appearance.dart';
import 'package:odin/features/settings/settings_section.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/streak_display.dart';
import 'package:odin/features/trackers/tracker_card.dart';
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
        expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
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
      expect(
        tester
            .widget<Checkbox>(
              find.descendant(of: check, matching: find.byType(Checkbox)),
            )
            .value,
        isTrue,
      );
      expect(find.text('Task history'), findsNothing);
      expect(find.text('Review pending'), findsNothing);
      expect(
        (await tasks.history(today)).map((event) => event.kind),
        containsAll(['add', 'completion']),
      );
      await tap(find.byTooltip('Next month'));
      expect(find.text('January 2027'), findsOneWidget);
      await tap(find.text('Today + 6 days'));
      expect(find.text('Second'), findsOneWidget);

      await tap(find.byTooltip('Actions for Second'));
      await tap(find.text('Delete'));
      expect(find.text('Second'), findsNothing);
      await tap(find.text('Undo'));
      expect(find.text('Second'), findsOneWidget);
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
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final saved = {completionStylePreference: CompletionStyle.round.index};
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

      Finder accentButton(String label) => find.descendant(
        of: find.widgetWithText(SettingRow, 'Accent color'),
        matching: find.text(label),
      );
      final themeSwitch = find.descendant(
        of: find.widgetWithText(SettingRow, 'Theme'),
        matching: find.byType(Switch),
      );
      Finder chip(String label) => find.widgetWithText(ChoiceChip, label);
      final card = find.byType(TrackerCard);
      final field = find.byType(TextField);
      OdinAppearance applied() => OdinAppearance.fromPreferences(saved);
      ThemeData previewTheme() => Theme.of(tester.element(card));
      await start();
      await tap(find.byTooltip('Settings'));
      await tap(accentButton('Emerald'));
      expect(find.byType(ChoiceChip), findsNWidgets(9));
      await tap(chip('Sapphire'));
      expect(tester.widget<Switch>(themeSwitch).value, isFalse);
      await tap(accentButton('Sapphire'));
      await tap(chip('Custom'));
      expect(tester.widget<TextField>(field).controller!.text, '#599DF5');
      expect(previewTheme().brightness, Brightness.dark);
      expect(find.text('2 / 3'), findsOneWidget);
      expect(find.textContaining('Best: 2 weeks'), findsOneWidget);
      expect(find.byType(StreakDisplay), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        closeTo(2 / 3, .001),
      );
      final previewCheckbox = find.descendant(
        of: card,
        matching: find.byType(Checkbox),
      );
      expect(previewCheckbox.hitTestable(), findsNothing);
      expect(
        CheckboxTheme.of(tester.element(previewCheckbox)).shape,
        isA<CircleBorder>(),
      );
      await tap(find.text('Cancel'));
      expect(applied().custom, isNull);
      await tap(themeSwitch);
      expect(tester.widget<Switch>(themeSwitch).value, isTrue);
      final freezeSwitch = find.descendant(
        of: find.widgetWithText(SwitchListTile, 'Enable Streak Freeze'),
        matching: find.byType(Switch),
      );
      expect(tester.getSize(themeSwitch), tester.getSize(freezeSwitch));
      expect(
        tester.widget<Switch>(themeSwitch).activeTrackColor,
        tester.widget<Switch>(freezeSwitch).activeTrackColor,
      );
      expect(applied().accent, const Color(0xff245eaa));
      await tap(accentButton('Sapphire'));
      await tap(chip('Custom'));
      expect(tester.widget<TextField>(field).controller!.text, '#245EAA');
      expect(previewTheme().brightness, Brightness.light);
      final editor = tester.widget<AlertDialog>(find.byType(AlertDialog));
      expect(editor.shape, odinEditorShape);
      expect(editor.insetPadding, odinEditorInsets);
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
      expect(
        previewTheme().colorScheme.primary,
        correctedAccent(Colors.white, OdinPalette.light),
      );
      await tap(find.text('Do not adjust'));
      expect(previewTheme().colorScheme.primary, Colors.white);
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(find.text('Apply').hitTestable(), findsOneWidget);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tap(find.text('Apply'));
      expect(find.text('Apply anyway?'), findsOneWidget);
      expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog).last).shape,
        odinEditorShape,
      );
      await tap(find.text('Cancel').last);
      expect(tester.widget<TextField>(field).controller!.text, '#FFFFFF');
      expect(applied().preset, 1);
      await tap(find.text('Apply'));
      await tap(find.text('Apply').last);
      expect(applied().isCustom, isTrue);
      expect(applied().accent, Colors.white);
      expect(applied().doNotAdjust, isTrue);
      final recoverySwitch = tester.widget<Switch>(themeSwitch);
      expect(recoverySwitch.activeTrackColor, OdinPalette.light.text);
      expect(recoverySwitch.activeThumbColor, OdinPalette.light.surface);

      await tap(accentButton('Custom'));
      await tap(chip('Emerald'));
      await start();
      await tap(find.byTooltip('Settings'));
      await tap(accentButton('Emerald'));
      await tap(chip('Custom'));
      expect(tester.widget<TextField>(field).controller!.text, '#FFFFFF');
      await tester.enterText(field, '#336699');
      await tap(find.text('Cancel'));
      expect(applied().preset, 0);
      expect(applied().custom, Colors.white);
    },
  );

  testWidgets('Wide Windows accent selector uses circular preset buttons', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var appearance = const OdinAppearance();
    Future<void> start() => tester.pumpWidget(
      MaterialApp(
        theme: obsidian(appearance.accent, false, palette: appearance.palette),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 760,
              child: Appearance(appearance, false, CompletionStyle.classic, (
                _,
                value,
              ) async {
                appearance = OdinAppearance.fromPreferences({
                  appearancePreference: value,
                });
              }, interfaceScale: 0),
            ),
          ),
        ),
      ),
    );
    final custom = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'Custom',
    );
    final swatch = find.descendant(
      of: custom,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint &&
            widget.painter != null &&
            widget.size == const Size.square(16),
      ),
    );
    await start();
    expect(swatch, findsOneWidget);
    final silver = find.byTooltip('Silver');
    expect(silver, findsOneWidget);
    expect(tester.getCenter(custom).dy, tester.getCenter(silver).dy);
    expect(find.byType(ChoiceChip), findsNothing);
    appearance = appearance.copyWith(
      preset: OdinAppearance.customIndex,
      custom: const Color(0xff336699),
    );
    await start();
    expect(swatch, findsNothing);
    expect(tester.widget<IconButton>(custom).isSelected, isTrue);
    final circle = find.descendant(
      of: custom,
      matching: find.byType(CircleAvatar),
    );
    expect(
      tester.widget<CircleAvatar>(circle).backgroundColor,
      appearance.accent,
    );
    await tester.tap(find.byTooltip('Emerald'));
    await start();
    expect(swatch, findsOneWidget);
    expect(appearance.custom, const Color(0xff336699));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Switch thumb colors stay consistent during hover and hold', (
    tester,
  ) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    const themeSwitch = ValueKey('theme switch');
    const settingsSwitch = ValueKey('settings switch');
    final switches = [
      find.byKey(themeSwitch),
      find.descendant(
        of: find.byKey(settingsSwitch),
        matching: find.byType(Switch),
      ),
    ];
    const away = Offset(0, 200);

    for (final palette in OdinPalette.values) {
      final theme = obsidian(palette.preset(2), false, palette: palette);
      final scheme = theme.colorScheme;
      var themeValue = true, settingsValue = true;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => Column(
                children: [
                  Switch(
                    key: themeSwitch,
                    value: themeValue,
                    onChanged: (value) => update(() => themeValue = value),
                  ),
                  SwitchListTile(
                    key: settingsSwitch,
                    title: const Text('Regular setting'),
                    value: settingsValue,
                    onChanged: (value) => update(() => settingsValue = value),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      for (final toggle in switches) {
        void expectThumb({required bool selected}) {
          final paint = paints
            ..rrect(
              color: selected ? scheme.primary : scheme.surfaceContainerHighest,
            )
            ..rrect();
          paint.rrect(color: selected ? scheme.onPrimary : scheme.outline);
          expect(toggle, paint);
        }

        final center = tester.getCenter(toggle);
        await mouse.moveTo(center);
        await tester.pumpAndSettle();
        expectThumb(selected: true);
        await mouse.down(center);
        await tester.pumpAndSettle();
        expect(tester.widget<Switch>(toggle).value, isTrue);
        expectThumb(selected: true);
        await mouse.up();
        await tester.pumpAndSettle();
        expect(tester.widget<Switch>(toggle).value, isFalse);
        expectThumb(selected: false);

        await mouse.moveTo(away);
        await tester.pumpAndSettle();
        final touch = await tester.startGesture(center);
        await tester.pumpAndSettle();
        expect(tester.widget<Switch>(toggle).value, isFalse);
        expectThumb(selected: false);
        await touch.up();
        await tester.pumpAndSettle();
        expect(tester.widget<Switch>(toggle).value, isTrue);
        expectThumb(selected: true);
      }
    }
  });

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
      final oldPreset = OdinAppearance.fromPreferences({
        appearancePreference: (1 << 25) | (1 << 24) | 0x3fb950,
      });
      expect(oldPreset.custom, const Color(0xff3fb950));
      expect(oldPreset.doNotAdjust, isTrue);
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
