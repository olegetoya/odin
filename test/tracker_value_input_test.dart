import 'package:drift/native.dart';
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
import 'package:odin/features/trackers/tracker_row.dart';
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
      for (final kind in TrackerKind.values) {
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
      expect(find.byType(TrackerValueInput), findsNWidgets(6));
      final cards = tester.widgetList<TrackerCard>(find.byType(TrackerCard));
      expect(
        cards.map((card) => card.tracker.kind).toSet(),
        TrackerKind.values.toSet(),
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
      final rejected = tester.widget<TextField>(
        inside(TrackerKind.duration, find.byType(TextField)),
      );
      expect(rejected.controller!.text, '02:05');
      expect(rejected.decoration!.focusedBorder, isA<OutlineInputBorder>());
      await type(TrackerKind.duration, '23:59');
      expect(await value(TrackerKind.duration), 1439);
      await type(TrackerKind.duration, '24:00');
      expect(await value(TrackerKind.duration), 1440);
      await type(TrackerKind.duration, '24:01');
      expect(await value(TrackerKind.duration), 1440);
      expect(rejected.controller!.text, '24:00');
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
      expect(await value(TrackerKind.time), 0);
      await tap(find.text('Save'));
      expect(await value(TrackerKind.time), isNull);
      await tap(find.text('Undo'));
      expect(await value(TrackerKind.time), 0);
      await tap(timeButton);
      final hours = find.byKey(const ValueKey('time-hour-input'));
      final minutes = find.byKey(const ValueKey('time-minute-input'));
      final dial = find.byKey(const ValueKey('time-clock-dial'));
      expect(dial, findsOneWidget);
      expect(find.text('Choose time'), findsNothing);
      await tester.enterText(hours, '1');
      expect(tester.widget<TextField>(hours).focusNode!.hasFocus, isTrue);
      expect(tester.widget<TextField>(hours).controller!.text, '01');
      await tester.enterText(hours, '012');
      expect(tester.widget<TextField>(hours).controller!.text, '12');
      await tester.enterText(hours, '3');
      await tester.enterText(hours, '030');
      await tester.pump();
      expect(tester.widget<TextField>(hours).controller!.text, '03');
      expect(
        find.textContaining('Hours must be between 00 and 23.'),
        findsOneWidget,
      );
      await tester.enterText(minutes, '5');
      expect(tester.widget<TextField>(minutes).controller!.text, '05');
      await tester.enterText(minutes, '6');
      await tester.enterText(minutes, '060');
      await tester.pump();
      expect(tester.widget<TextField>(minutes).controller!.text, '06');
      expect(
        find.textContaining('Minutes must be between 00 and 59.'),
        findsOneWidget,
      );
      await tester.enterText(hours, '123');
      expect(tester.widget<TextField>(hours).controller!.text, '03');
      expect(await value(TrackerKind.time), 0);
      await tester.enterText(hours, '23');
      await tester.enterText(minutes, '59');
      await tap(find.text('Save'));
      expect(await value(TrackerKind.time), 1439);
      await tap(timeButton);
      expect(tester.widget<TextField>(hours).controller!.text, '23');
      expect(tester.widget<TextField>(minutes).controller!.text, '59');
      await tap(hours);
      await tester.ensureVisible(dial);
      final radius = tester.getSize(dial).width / 2;
      await tester.tapAt(tester.getCenter(dial) - Offset(0, radius * .51));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(hours).controller!.text, '12');
      await tester.tapAt(tester.getCenter(dial) + Offset(radius * .79, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(minutes).controller!.text, '15');
      await tap(hours);
      await tester.ensureVisible(dial);
      await tester.tapAt(tester.getCenter(dial) + Offset(radius * .79, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(hours).controller!.text, '03');
      expect(tester.widget<TextField>(minutes).controller!.text, '15');
      await tap(find.text('Save'));
      expect(await value(TrackerKind.time), 195);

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

      expect(
        tester.widget<TextField>(field(TrackerKind.numeric)).controller!.text,
        '-1.25',
      );

      await tap(find.byType(NavigationDestination).at(1));
      await tap(
        find.descendant(of: find.byType(Table), matching: find.text('7')),
      );
      await tap(find.byKey(const ValueKey(('trackers', false))));
      expect(find.byType(TrackerValueInput), findsNWidgets(6));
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
  for (final (width, scale) in [
    for (final width in [343.0, 360.0, 393.0, 411.0])
      for (final scale in [1.0, 1.3]) (width, scale),
  ]) {
    testWidgets('Android stepper inputs at $width px and text scale $scale', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final today = DateTime(2026, 12, 8);
      final repo = TrackerRepository(db, clock: () => today);
      const counterName = 'A very long Counter title with many words';
      const limitName = 'A long Limit title with a unit';
      await repo.create(
        TrackerDraft(
          title: counterName,
          kind: TrackerKind.counter,
          icon: TrackerIcon.fitness,
          unit: TrackerUnit.count,
          start: today,
        ),
      );
      await repo.create(
        TrackerDraft(
          title: limitName,
          kind: TrackerKind.limit,
          icon: TrackerIcon.check,
          unit: TrackerUnit.count,
          start: today,
          limit: 5,
        ),
      );
      final [counter, limit] = (await repo.read()).trackers;
      await repo.setValue(counter.id, today, 42);
      await repo.setValue(limit.id, today, 3);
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

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      for (final section in ['Today', 'Calendar', 'Trackers']) {
        if (section != 'Today') {
          await tap(
            find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text(section),
            ),
          );
        }
        Finder cardFor(String id) => find.byWidgetPredicate(
          (widget) => widget is TrackerCard && widget.tracker.id == id,
        );
        final counterCard = cardFor(counter.id);
        final limitCard = cardFor(limit.id);
        Finder field(Finder card) =>
            find.descendant(of: card, matching: find.byType(TextField));
        final counterField = field(counterCard);
        final limitField = field(limitCard);
        final plus = find.byTooltip('Increase $counterName');
        final minus = find.byTooltip('Decrease $counterName');

        for (final button in [
          plus,
          minus,
          find.byTooltip('Increase $limitName'),
          find.byTooltip('Decrease $limitName'),
        ]) {
          expect(button, findsOneWidget);
          expect(tester.getSize(button).width, greaterThanOrEqualTo(44));
          expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
        }
        if (width >= 343 && scale == 1) {
          expect(tester.widget<TrackerCard>(counterCard).stacked, isFalse);
          expect(tester.widget<TrackerCard>(limitCard).stacked, isFalse);
        }
        expect(
          find.descendant(of: limitCard, matching: find.text('5')),
          findsOneWidget,
        );
        expect(
          find.byTooltip('Manage $counterName'),
          section == 'Trackers' ? findsOneWidget : findsNothing,
        );
        expect(find.byTooltip('Hold and drag to reorder'), findsNothing);
        final prior = (await repo.read()).value(counter, today) as int;
        final settledWidth = tester.getSize(counterField).width;
        await tap(plus);
        expect((await repo.read()).value(counter, today), prior + 1);
        await tap(minus);
        expect((await repo.read()).value(counter, today), prior);
        expect(tester.getSize(counterField).width, settledWidth);
        await tester.ensureVisible(counterField);
        await tester.enterText(counterField, '123');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect((await repo.read()).value(counter, today), 123);
        await tester.ensureVisible(limitField);
        await tester.enterText(limitField, '0');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect((await repo.read()).value(limit, today), 0);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });
  }
  testWidgets(
    'Very narrow steppers stay editable with large text and long values',
    (tester) async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final today = DateTime(2026, 12, 8);
      final repo = TrackerRepository(db, clock: () => today);
      await repo.create(
        TrackerDraft(
          title: 'Water with a very long title',
          kind: TrackerKind.limit,
          icon: TrackerIcon.check,
          unit: TrackerUnit.milliliters,
          start: today,
          limit: 1500,
        ),
      );
      final tracker = (await repo.read()).trackers.single;
      await repo.setValue(tracker.id, today, 1250);
      final data = await repo.read();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 190,
                  child: TrackerRow(
                    tracker: tracker,
                    day: today,
                    today: today,
                    data: data,
                    repository: repo,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        tester.widget<TrackerCard>(find.byType(TrackerCard)).stacked,
        isTrue,
      );
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byTooltip('Increase ${tracker.title}'), findsOneWidget);
      expect(find.byTooltip('Decrease ${tracker.title}'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
