import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_card.dart';
import 'package:odin/features/trackers/tracker_icon_picker.dart';
import 'package:odin/features/trackers/habit_line.dart';
import 'package:odin/features/trackers/tracker_repository.dart';
import 'package:odin/features/trackers/tracker_value_input.dart';

void main() {
  testWidgets(
    'Every tracker has quick input and autosaves across Today, Trackers and past Calendar dates',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 760);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final today = DateTime(2026, 12, 8);
      final yesterday = DateTime(2026, 12, 7);
      final repo = TrackerRepository(db, clock: () => today);
      for (final kind in TrackerKind.values.where((kind) => !kind.legacy)) {
        await repo.create(
          TrackerDraft(
            title: kind.name,
            kind: kind,
            icon: TrackerIcon.check,
            unit: kind == TrackerKind.limit
                ? TrackerUnit.liters
                : kind.units.first,
            start: yesterday,
            target: 3,
            limit: kind == TrackerKind.limit ? 2 : null,
          ),
        );
      }
      await tester.pumpWidget(
        OdinApp(
          today: today,
          environment: Environment.production,
          tasks: TaskRepository(db),
          trackers: repo,
          preferences: const {},
          save: (_, _) async {},
        ),
      );
      await tester.pumpAndSettle();

      Finder control(TrackerKind kind) => find.byWidgetPredicate(
        (widget) =>
            (widget is TrackerValueInput && widget.tracker.kind == kind) ||
            (widget is HabitLine && widget.tracker.kind == kind),
      );
      Finder inside(TrackerKind kind, Finder finder) =>
          find.descendant(of: control(kind), matching: finder);
      Finder field(TrackerKind kind, [int index = 0]) =>
          inside(kind, find.byType(TextField)).at(index);
      Future<Object?> value(TrackerKind kind, [DateTime? day]) async {
        final data = await repo.read();
        return data
            .entry(
              data.trackers.singleWhere((tracker) => tracker.kind == kind),
              day ?? today,
            )
            ?.value;
      }

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> type(TrackerKind kind, String data, [int index = 0]) async {
        final finder = field(kind, index);
        await tester.ensureVisible(finder);
        await tester.enterText(finder, data);
        if (data.isEmpty) FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
      }

      expect(find.byType(TrackerValueInput), findsOneWidget);
      await tap(find.byKey(const ValueKey(('trackers', false))));
      expect(find.byType(TrackerValueInput), findsNWidgets(7));
      final cards = tester.widgetList<TrackerCard>(find.byType(TrackerCard));
      expect(
        cards.map((card) => card.tracker.kind).toSet(),
        TrackerKind.values.where((kind) => !kind.legacy).toSet(),
      );
      for (final card in cards) {
        expect(
          find.descendant(
            of: find.byWidget(card),
            matching: find.byWidgetPredicate(
              (w) => w is TrackerGlyph && w.icon == card.tracker.icon,
            ),
          ),
          findsWidgets,
        );
      }

      for (final kind in [TrackerKind.daily, TrackerKind.weekly]) {
        final check = inside(kind, find.byType(Checkbox));
        expect(tester.widget<Checkbox>(check).value, isFalse);
        await tap(check);
        expect(await value(kind), isTrue);
        await tap(check);
        expect(await value(kind), isNull);
        expect(tester.widget<Checkbox>(check).value, isFalse);
      }
      expect(find.text('Undo'), findsNothing);

      await type(TrackerKind.numeric, '0');
      expect(await value(TrackerKind.numeric), 0);
      await type(TrackerKind.numeric, '-');
      expect(await value(TrackerKind.numeric), 0);
      expect(find.text('Enter a valid number.'), findsOneWidget);
      await type(TrackerKind.numeric, '-1,25');
      expect(await value(TrackerKind.numeric), -1.25);

      final plus = find.byTooltip('Increase counter');
      final minus = find.byTooltip('Decrease counter');
      await tester.ensureVisible(plus);
      await tester.pumpAndSettle();
      final plusX = tester.getCenter(plus).dx;
      final minusX = tester.getCenter(minus).dx;
      for (var i = 0; i < 12; i++) {
        await tester.tap(plus);
      }
      await tester.tap(minus);
      await tester.pumpAndSettle();
      expect(await value(TrackerKind.counter), 11);
      expect(find.text('Undo'), findsNothing);
      expect(tester.getCenter(plus).dx, plusX);
      expect(tester.getCenter(minus).dx, minusX);
      expect(find.byTooltip('Value actions for counter'), findsNothing);
      await tap(find.byType(NavigationDestination).at(2));
      await tap(find.byTooltip('Manage counter'));
      expect(find.text('Clear value'), findsNothing);
      expect(find.text('History'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await type(TrackerKind.counter, '');
      expect(await value(TrackerKind.counter), isNull);
      expect(find.text('Value cleared'), findsOneWidget);
      await tap(find.text('Undo'));
      expect(await value(TrackerKind.counter), 11);
      await tap(find.byType(NavigationDestination).at(0));
      await tap(find.byKey(const ValueKey(('trackers', false))));

      final duration = inside(TrackerKind.duration, find.byType(Slider));
      await tap(duration);
      final approximate = await value(TrackerKind.duration) as int;
      expect(approximate, inInclusiveRange(600, 840));
      expect(
        inside(TrackerKind.duration, find.byType(TextField)),
        findsOneWidget,
      );
      await type(TrackerKind.duration, '2:05');
      expect(await value(TrackerKind.duration), 125);
      await type(TrackerKind.duration, '24:05');
      expect(await value(TrackerKind.duration), 125);
      expect(find.text('Enter a duration from 0 to 24 hours.'), findsOneWidget);
      await type(TrackerKind.duration, '0:00');
      expect(await value(TrackerKind.duration), 0);
      await type(TrackerKind.duration, '');
      expect(await value(TrackerKind.duration), isNull);
      await tap(find.text('Undo'));
      expect(await value(TrackerKind.duration), 0);
      await type(TrackerKind.duration, '3:05');
      expect(await value(TrackerKind.duration), 185);

      final rating = inside(TrackerKind.rating, find.byType(Slider));
      await tester.ensureVisible(rating);
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(rating) + const Offset(20, 0));
      await tester.pumpAndSettle();
      expect(await value(TrackerKind.rating), inInclusiveRange(6, 10));

      final ratingButton = inside(TrackerKind.rating, find.byType(TextButton));
      final score = await value(TrackerKind.rating);
      await tap(ratingButton);
      await tap(find.text('Reset'));
      expect(await value(TrackerKind.rating), isNull);
      await tap(find.text('Undo'));
      expect(await value(TrackerKind.rating), score);

      final timeButton = inside(TrackerKind.time, find.byType(TextButton));
      final current = (await repo.read()).trackers.singleWhere(
        (t) => t.kind == TrackerKind.time,
      );
      await repo.setValue(current.id, today, 0);
      await tester.pumpAndSettle();
      await tap(timeButton);
      await tap(find.text('Cancel'));
      expect(await value(TrackerKind.time), 0);
      await tap(timeButton);
      await tap(find.text('Reset'));
      expect(await value(TrackerKind.time), isNull);
      await tap(find.text('Undo'));
      expect(await value(TrackerKind.time), 0);
      await tap(timeButton);
      await tap(find.text('Choose time'));
      await tap(find.text('OK'));
      expect(await value(TrackerKind.time), inInclusiveRange(0, 1439));

      await type(TrackerKind.limit, '1.5');
      await tap(find.byTooltip('Increase limit'));
      expect(await value(TrackerKind.limit), 2.5);
      expect(find.text('2 L'), findsOneWidget);
      expect(
        tester.widget<TextField>(field(TrackerKind.limit)).style?.color,
        isNotNull,
      );
      await tap(find.byTooltip('Decrease limit'));
      expect(await value(TrackerKind.limit), 1.5);
      final limitPlus = find.byTooltip('Increase limit');
      final limitX = tester.getCenter(limitPlus).dx;
      await type(TrackerKind.limit, '0');
      expect(await value(TrackerKind.limit), 0);
      await type(TrackerKind.limit, '');
      expect(await value(TrackerKind.limit), isNull);
      expect(tester.getCenter(limitPlus).dx, limitX);
      await tap(find.text('Undo'));
      expect(await value(TrackerKind.limit), 0);

      final text = field(TrackerKind.text);
      await tester.ensureVisible(text);
      const unicode = 'Кириллица · é é · 日本語 · עברית · 🧑🏽‍🚀';
      await tester.showKeyboard(text);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: unicode,
          composing: TextRange(start: 0, end: 9),
          selection: TextSelection.collapsed(offset: 9),
        ),
      );
      await tester.pump(const Duration(milliseconds: 450));
      expect(await value(TrackerKind.text), isNull);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: unicode,
          selection: TextSelection.collapsed(offset: 9),
        ),
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(await value(TrackerKind.text), unicode);

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') return {'text': unicode};
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.enterText(text, '');
      await tester
          .state<EditableTextState>(
            find.descendant(of: text, matching: find.byType(EditableText)),
          )
          .pasteText(SelectionChangedCause.toolbar);
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(await value(TrackerKind.text), unicode);
      final longNote = '$unicode\nПервая строка\nSecond line\n最後の行';
      await tester.enterText(text, longNote);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(await value(TrackerKind.text), longNote);
      final noteField = tester.widget<TextField>(text);
      expect(noteField.controller!.selection.baseOffset, 0);
      expect(noteField.scrollController!.offset, 0);
      await tester.enterText(text, 'Saved on navigation');
      await tester.tap(find.byType(NavigationDestination).at(2));
      await tester.pumpAndSettle();
      expect(await value(TrackerKind.text), 'Saved on navigation');
      await type(TrackerKind.text, '');
      expect(await value(TrackerKind.text), isNull);
      await tap(find.text('Undo'));
      expect(await value(TrackerKind.text), 'Saved on navigation');
      expect(
        tester.widget<TextField>(field(TrackerKind.text)).controller!.text,
        'Saved on navigation',
      );
      expect(
        tester.widget<TextField>(field(TrackerKind.numeric)).controller!.text,
        '-1.25',
      );

      await tap(find.byType(NavigationDestination).at(1));
      await tap(
        find.descendant(of: find.byType(Table), matching: find.text('7')),
      );
      await tap(find.byKey(const ValueKey(('trackers', false))));
      expect(find.byType(TrackerValueInput), findsNWidgets(7));
      expect(
        tester.widget<TextField>(field(TrackerKind.numeric)).controller!.text,
        '',
      );
      await type(TrackerKind.numeric, '12');
      expect(await value(TrackerKind.numeric, yesterday), 12);
      expect(await value(TrackerKind.numeric), -1.25);
      await type(TrackerKind.numeric, '');
      expect(await value(TrackerKind.numeric, yesterday), isNull);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'A collapsed counter on a narrow Today opens the same live value editor',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final today = DateTime(2026, 12, 8);
      final repo = TrackerRepository(db, clock: () => today);
      await repo.create(
        TrackerDraft(
          title: 'Steps 歩数',
          kind: TrackerKind.counter,
          icon: TrackerIcon.fitness,
          unit: TrackerUnit.count,
          start: today,
        ),
      );
      final tracker = (await repo.read()).trackers.single;
      await repo.setValue(tracker.id, today, 999999);
      await tester.pumpWidget(
        OdinApp(
          today: today,
          environment: Environment.production,
          tasks: TaskRepository(db),
          trackers: repo,
          preferences: const {},
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey(('trackers', false))), findsNothing);
      final preview = find.text('999999 count');
      await tester.ensureVisible(preview);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      final plus = find.byTooltip('Increase Steps 歩数');
      final original = tester.getCenter(plus).dx;
      await tester.tap(plus);
      await tester.tap(plus);
      await tester.pumpAndSettle();
      expect(tester.getCenter(plus).dx, original);
      expect((await repo.read()).value(tracker, today), 1000001);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('1000001 count'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
