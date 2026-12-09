import 'package:drift/native.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/app/obsidian.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/today/dashboard_layout.dart';
import 'package:odin/features/trackers/streak_display.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_card.dart';
import 'package:odin/features/trackers/tracker_icon_picker.dart';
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
  testWidgets('Add tracker starts fresh and legacy Boolean reopens as Yes/No', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 870));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TrackerRepository(db, clock: () => today);
    await repo.create(
      TrackerDraft(
        title: 'Legacy yes/no',
        kind: TrackerKind.boolean,
        icon: TrackerIcon.pets,
        unit: TrackerUnit.unitless,
        start: today,
      ),
    );
    await openApp(tester, db);
    await tap(tester, find.text('Trackers'));
    await tap(tester, find.text('Add tracker'));
    expect(find.text('Daily habit'), findsOneWidget);
    expect(find.text('Icon · Checkmark'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byType(TextFormField).first)
          .initialValue,
      isEmpty,
    );
    expect(find.text('10'), findsOneWidget);
    await tap(tester, find.byType(DropdownButton<TrackerKind>));
    await tap(tester, find.text('Weekly habit').hitTestable().last);
    final xp = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'XP per weekly goal',
    );
    expect(tester.widget<TextField>(xp).controller!.text, '30');
    expect(
      tester
          .widget<DropdownButton<int>>(find.byType(DropdownButton<int>))
          .value,
      1,
    );
    await tap(tester, find.byType(DropdownButton<TrackerKind>));
    await tap(tester, find.text('Yes/No').hitTestable().last);
    expect(find.text('XP per completion'), findsNothing);
    await tap(tester, find.text('Cancel'));
    await tap(tester, find.text('Add tracker'));
    expect(find.text('Daily habit'), findsOneWidget);
    expect(find.text('Icon · Checkmark'), findsOneWidget);
    await tap(tester, find.text('Cancel'));

    await tap(tester, find.byTooltip('Manage Legacy yes/no'));
    await tap(tester, find.text('Edit tracker'));
    expect(find.textContaining('Yes/No ·'), findsOneWidget);
    expect(find.text('Icon · Pets'), findsOneWidget);
    expect((await repo.read()).trackers.single.kind, TrackerKind.boolean);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets(
    'Compact tracker controls and desktop day panels share the refined layout',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => today);
      for (final (kind, value) in [
        (TrackerKind.counter, 5),
        (TrackerKind.text, 'A saved note'),
        (TrackerKind.duration, 125),
        (TrackerKind.rating, null),
        (TrackerKind.weekly, true),
        (TrackerKind.daily, true),
        (TrackerKind.limit, 6),
      ]) {
        await repo.create(
          TrackerDraft(
            title: '${kind.name} sample',
            kind: kind,
            icon: TrackerIcon.check,
            unit: kind.units.first,
            start: today,
            limit: kind == TrackerKind.limit ? 5 : null,
          ),
        );
        if (value != null) {
          final tracker = (await repo.read()).trackers.last;
          await repo.setValue(tracker.id, today, value);
        }
      }
      await openApp(tester, db);
      final tasks = find.byKey(const ValueKey(DashboardPanel.tasks));
      final trackers = find.byKey(const ValueKey(DashboardPanel.trackers));
      expect(tester.getRect(tasks).bottom, tester.getRect(trackers).bottom);
      expect(find.text('Weekly'), findsOneWidget);
      expect(find.text('Counter'), findsNothing);
      expect(find.text('Weekly habit'), findsNothing);

      Finder card(TrackerKind kind) => find.byWidgetPredicate(
        (w) => w is TrackerCard && w.tracker.kind == kind,
      );
      Finder inside(TrackerKind kind, Finder widget) =>
          find.descendant(of: card(kind), matching: widget);
      final duration = inside(TrackerKind.duration, find.byType(Slider));
      final rating = inside(TrackerKind.rating, find.byType(Slider));
      for (final slider in [duration, rating]) {
        expect(
          SliderTheme.of(tester.element(slider)).inactiveTrackColor,
          progressTrack,
        );
        expect(tester.getSize(slider).width, greaterThan(250));
      }
      final durationField = inside(
        TrackerKind.duration,
        find.byType(TextField),
      );
      expect(tester.widget<TextField>(durationField).controller!.text, '2:05');
      expect(
        tester.getRect(durationField).bottom,
        lessThan(tester.getRect(duration).top),
      );
      final weeklyBar = inside(
        TrackerKind.weekly,
        find.byType(LinearProgressIndicator),
      );
      expect(
        tester.getRect(card(TrackerKind.weekly)).bottom -
            tester.getRect(weeklyBar).bottom,
        greaterThanOrEqualTo(12),
      );

      await tap(tester, find.widgetWithText(ListTile, 'Trackers'));
      for (final kind in [
        TrackerKind.counter,
        TrackerKind.text,
        TrackerKind.duration,
        TrackerKind.limit,
      ]) {
        final field = tester.widget<TextField>(
          inside(kind, find.byType(TextField)),
        );
        expect(field.decoration!.labelText, isNull);
        expect(field.decoration!.label, isNull);
      }
      expect(inside(TrackerKind.limit, find.text('5')), findsOneWidget);
      expect(
        tester
            .widget<TextField>(
              inside(TrackerKind.limit, find.byType(TextField)),
            )
            .style
            ?.color,
        Theme.of(tester.element(card(TrackerKind.limit))).colorScheme.error,
      );

      await tap(tester, find.widgetWithText(ListTile, 'Calendar'));
      final month = find.byKey(const ValueKey('Calendar month'));
      final day = find.byKey(const ValueKey('Calendar day summary'));
      expect(tester.getRect(month).right, lessThan(tester.getRect(day).left));
      expect(tester.getRect(month).top, tester.getRect(day).top);
      expect(tester.getSize(month).height, tester.getSize(day).height);
      final table = find.descendant(of: month, matching: find.byType(Table));
      expect(tester.getSize(table).width, 392);
      await tap(tester, find.text('Show all trackers'));
      expect(find.text('Daily'), findsOneWidget);
      expect(find.text('Measurement'), findsNothing);
      await tester.binding.setSurfaceSize(const Size(1600, 900));
      await tester.pumpAndSettle();
      expect(tester.getSize(table).width, 392);
      expect(tester.getSize(day).width, 230);
      await tester.binding.setSurfaceSize(const Size(2200, 900));
      await tester.pumpAndSettle();
      expect(tester.getSize(table).width, 392);
      expect(tester.getSize(day).width, 230);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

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
      final dialogRect = tester.getRect(
        find.byWidget(tester.widget<Dialog>(dialog).child!),
      );
      expect(dialogRect.width, closeTo(360 * .92, .001));
      expect(dialogRect.height, closeTo(780 * .65, .001));
      expect(dialogRect.center.dx, closeTo(180, .001));
      expect(dialogRect.center.dy, closeTo(390, .001));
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
        expect(glyph.width, 24);
        expect(glyph.height, 24);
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
      final title = tester.getRect(find.text('Choose icon'));
      final cancel = tester.getRect(find.text('Cancel').last);
      final confirm = tester.getRect(find.text('Select icon'));
      final lifestyle = tester.getTopLeft(find.text('Lifestyle'));
      await tap(tester, cell(TrackerIcon.pets));
      expect(
        tester.getTopLeft(find.text('Lifestyle')).dy,
        lessThan(lifestyle.dy),
      );
      expect(tester.getRect(find.text('Choose icon')), title);
      expect(tester.getRect(find.text('Cancel').last), cancel);
      expect(tester.getRect(find.text('Select icon')), confirm);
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
    'Icon picker keeps a bounded modal and adapts square cells to the viewport',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(1000, 650));
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => chooseTrackerIcon(context, TrackerIcon.check),
              child: const Text('Open picker'),
            ),
          ),
        ),
      );
      await tap(tester, find.text('Open picker'));
      final dialog = find.byType(Dialog);
      Finder panel() => find.byWidget(tester.widget<Dialog>(dialog).child!);
      final windows =
          Theme.of(tester.element(dialog)).platform == TargetPlatform.windows;
      final preferredWidth = windows ? 440.0 : 420.0;
      expect(tester.getSize(panel()).width, preferredWidth);
      expect(tester.getSize(panel()).height, windows ? 520.0 : 650 * .65);

      await tester.binding.setSurfaceSize(const Size(1680, 980));
      await tester.pumpAndSettle();
      expect(tester.getSize(panel()).width, preferredWidth);
      expect(tester.getSize(panel()).height, windows ? 520.0 : 980 * .65);
      expect(tester.getCenter(panel()), const Offset(840, 490));

      final generalIcons = TrackerIcon.values
          .where((icon) => icon.category == 'General')
          .toList();
      Finder cell(int index) => find.byKey(ValueKey(generalIcons[index]));
      expect(tester.getSize(cell(0)), const Size(48, 48));
      expect(tester.getTopLeft(cell(0)).dy, tester.getTopLeft(cell(6)).dy);
      expect(
        tester.getTopLeft(cell(7)).dy,
        greaterThan(tester.getTopLeft(cell(0)).dy),
      );

      await tester.binding.setSurfaceSize(const Size(360, 480));
      await tester.pumpAndSettle();
      final size = tester.getSize(cell(0));
      expect(size.width, inInclusiveRange(44, 48));
      expect(size.height, size.width);
      expect(tester.getTopLeft(cell(0)).dy, tester.getTopLeft(cell(5)).dy);
      expect(
        tester.getTopLeft(cell(6)).dy,
        greaterThan(tester.getTopLeft(cell(0)).dy),
      );
      expect(find.text('Select icon').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );

  testWidgets(
    'Windows tracker grid follows count and width limits, aligns rows and preserves drag order',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => today);
      Future<String?> add(int index, TrackerKind kind) => repo.create(
        TrackerDraft(
          title: 'Tracker $index',
          kind: kind,
          icon: TrackerIcon.fitness,
          unit: kind.units.first,
          start: today,
          limit: kind == TrackerKind.limit ? 25 : null,
        ),
      );
      await add(0, TrackerKind.daily);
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
      expect(tester.getSize(card(0)).width, TrackerCard.maxDesktopWidth);
      await add(1, TrackerKind.counter);
      await add(2, TrackerKind.weekly);
      await add(3, TrackerKind.boolean);
      await add(4, TrackerKind.limit);
      await tester.binding.setSurfaceSize(const Size(2200, 1000));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(card(0)).dx, tester.getTopLeft(card(4)).dx);
      expect(tester.getSize(card(0)).height, tester.getSize(card(1)).height);
      expect(tester.getSize(card(1)).width, TrackerCard.maxDesktopWidth);

      await add(5, TrackerKind.numeric);
      await tester.binding.setSurfaceSize(const Size(980, 1000));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(card(0)).dx, tester.getTopLeft(card(1)).dx);
      await tester.binding.setSurfaceSize(const Size(1000, 1000));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(card(0)).dy, tester.getTopLeft(card(1)).dy);
      expect(tester.getSize(card(0)).height, tester.getSize(card(1)).height);
      expect(tester.getSize(card(2)).height, tester.getSize(card(3)).height);
      expect(
        tester.getSize(card(2)).height,
        greaterThan(tester.getSize(card(0)).height),
      );
      for (final index in [1, 4]) {
        expect(tester.widget<TrackerCard>(card(index)).stacked, isFalse);
      }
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
        'Tracker 5',
      ]);
      for (var index = 6; index < 10; index++) {
        await add(index, TrackerKind.counter);
      }
      await tester.binding.setSurfaceSize(const Size(2200, 1000));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(card(1)).dy, tester.getTopLeft(card(2)).dy);
      expect(tester.getTopLeft(card(3)).dx, tester.getTopLeft(card(1)).dx);
      expect(tester.getSize(card(1)).width, TrackerCard.maxDesktopWidth);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
