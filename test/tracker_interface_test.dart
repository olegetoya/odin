import 'package:drift/native.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/streak_display.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_card.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

final today = DateTime(2026, 12, 9);

Future<void> openApp(WidgetTester tester, OdinDatabase db) async {
  await tester.pumpWidget(
    OdinApp(
      today: today,
      environment: Environment.production,
      tasks: TaskRepository(db),
      trackers: TrackerRepository(db, clock: () => today),
      preferences: await db.preferences(),
      save: db.save,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Android icon catalog preserves accent, selection and legacy icons',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => today);
      await repo.create(
        TrackerDraft(
          title: 'Чтение 本',
          kind: TrackerKind.weekly,
          icon: TrackerIcon.book,
          unit: TrackerUnit.unitless,
          start: today,
          target: 4,
        ),
      );
      await db.save('accent', 0xffe6bc74);
      await openApp(tester, db);
      expect(find.text('ODIN'), findsNothing);
      expect(
        tester.getCenter(find.text('Today').first).dy,
        lessThan(tester.getCenter(find.byTooltip('Settings')).dy + 10),
      );
      await tap(tester, find.byTooltip('Settings'));
      await tap(tester, find.byTooltip('Back to Today'));
      await tap(tester, find.text('Trackers').last);
      await tap(tester, find.byTooltip('Manage Чтение 本'));
      await tap(tester, find.text('Edit tracker'));
      await tap(tester, find.text('Icon · Book'));
      final dialog = find.byType(Dialog).last;
      final headers = [
        'General',
        'Sports',
        'Education',
        'Hobbies',
        'Health',
        'Lifestyle',
      ];
      final positions = [
        for (final header in headers) tester.getTopLeft(find.text(header)).dy,
      ];
      expect(positions, orderedEquals([...positions]..sort()));
      final glyphs = tester.widgetList<SvgPicture>(
        find.descendant(of: dialog, matching: find.byType(SvgPicture)),
      );
      expect(glyphs, hasLength(100));
      for (final glyph in glyphs) {
        expect(
          glyph.colorFilter,
          const ColorFilter.mode(Color(0xffe6bc74), BlendMode.srcIn),
        );
      }

      Finder cell(TrackerIcon icon) => find.byKey(ValueKey(icon));
      Semantics selection(TrackerIcon icon) => tester.widget<Semantics>(
        find
            .ancestor(
              of: cell(icon),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Semantics && widget.properties.selected != null,
              ),
            )
            .first,
      );
      expect(selection(TrackerIcon.book).properties.selected, isTrue);
      await tap(tester, cell(TrackerIcon.pets));
      expect(selection(TrackerIcon.book).properties.selected, isFalse);
      expect(selection(TrackerIcon.pets).properties.selected, isTrue);
      await tap(tester, find.text('Select icon'));
      await tap(tester, find.text('Save'));
      expect((await repo.read()).trackers.single.icon, TrackerIcon.pets);

      await tap(tester, find.byTooltip('Manage Чтение 本'));
      await tap(tester, find.text('Edit tracker'));
      await tap(tester, find.text('Icon · Pets'));
      expect(cell(TrackerIcon.pets).hitTestable(), findsOneWidget);
      expect(selection(TrackerIcon.pets).properties.selected, isTrue);
      expect(TrackerIcon.fromId('future-icon'), TrackerIcon.check);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Windows tracker grid caps widths and supports dragging between rows and columns',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => today);
      for (var index = 0; index < 5; index++) {
        await repo.create(
          TrackerDraft(
            title: 'Tracker $index',
            kind: index == 0 ? TrackerKind.daily : TrackerKind.weekly,
            icon: TrackerIcon.fitness,
            unit: TrackerUnit.unitless,
            start: today,
          ),
        );
      }
      await openApp(tester, db);
      Finder card(int index) => find.byWidgetPredicate(
        (widget) =>
            widget is TrackerCard && widget.tracker.title == 'Tracker $index',
      );
      final todayCard = card(0);
      final checkbox = find.descendant(
        of: todayCard,
        matching: find.byType(Checkbox),
      );
      final streak = find.descendant(
        of: todayCard,
        matching: find.byType(StreakDisplay),
      );
      expect(
        tester.getRect(streak).left,
        greaterThanOrEqualTo(tester.getRect(checkbox).right),
      );
      expect(tester.getCenter(streak).dy, tester.getCenter(checkbox).dy);
      expect(find.textContaining('Best:'), findsNothing);
      await tap(tester, find.widgetWithText(ListTile, 'Trackers'));
      expect(tester.getTopLeft(card(0)).dy, tester.getTopLeft(card(1)).dy);
      expect(
        tester.getTopLeft(card(2)).dy,
        greaterThan(tester.getTopLeft(card(1)).dy),
      );

      final handle = find.descendant(
        of: card(0),
        matching: find.byTooltip('Drag to reorder'),
      );
      final from = tester.getCenter(handle);
      final to = tester.getCenter(card(3));
      await tester.dragFrom(from, to - from);
      await tester.pumpAndSettle();
      expect((await repo.read()).trackers.map((tracker) => tracker.title), [
        'Tracker 1',
        'Tracker 2',
        'Tracker 3',
        'Tracker 0',
        'Tracker 4',
      ]);
      await tester.binding.setSurfaceSize(const Size(2200, 1000));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(card(1)).dy, tester.getTopLeft(card(3)).dy);
      expect(tester.getSize(card(1)).width, TrackerCard.maxDesktopWidth);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
