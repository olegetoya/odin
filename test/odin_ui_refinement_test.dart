import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/obsidian.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/calendar/calendar.dart';
import 'package:odin/features/insights/insights.dart';
import 'package:odin/features/reviews/review_repository.dart';
import 'package:odin/features/reviews/review_workspace.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_panel.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_editor.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

const platforms = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.windows,
});
const accent = Color(0xff9f66df);
final today = DateTime(2026, 12, 17);
bool get windows => defaultTargetPlatform == TargetPlatform.windows;

Future<void> viewport(WidgetTester tester, Size size, double scale) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Statistics tiles open one gallery and dismissal preserves the page',
    (tester) async {
      await viewport(
        tester,
        windows ? const Size(1000, 760) : const Size(360, 700),
        windows ? 1 : 1.3,
      );
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final facts = await ReviewWorkspace(
        TaskRepository(db),
        TrackerRepository(db),
        ReviewRepository(db),
      ).read();
      await tester.pumpWidget(
        MaterialApp(
          theme: obsidian(
            accent,
            false,
            palette: windows ? OdinPalette.light : OdinPalette.dark,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: InsightsPage(facts, today, (_) {}, db),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final add = find.widgetWithText(OutlinedButton, 'Add');
      final open = tester.widget<OutlinedButton>(add).onPressed!;
      open();
      open();
      await tester.pumpAndSettle();
      final goal = find.widgetWithText(OutlinedButton, 'Goal');
      final statistic = find.widgetWithText(OutlinedButton, 'Statistic');
      expect(find.text('Create'), findsOneWidget);
      expect(find.text('Track a target'), findsOneWidget);
      expect(find.text('Analyze your data'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
      expect(tester.getSize(goal), tester.getSize(statistic));
      expect(tester.getTopLeft(goal).dy, tester.getTopLeft(statistic).dy);
      expect(tester.widget<Icon>(find.byIcon(Icons.adjust)).color, accent);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Create'), findsNothing);
      expect(find.text('Add goal'), findsNothing);
      expect(find.text('Add statistic'), findsNothing);

      for (final (tile, name) in [(goal, 'goal'), (statistic, 'statistic')]) {
        await tap(tester, add);
        await tap(tester, tile);
        expect(find.text('Add $name'), findsOneWidget);
        await tap(tester, find.byTooltip('Close $name gallery'));
      }
      if (!windows) {
        tester.view.physicalSize = const Size(300, 580);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        await tester.pumpAndSettle();
        await tap(tester, add);
        expect(
          tester.getRect(goal).bottom,
          lessThan(tester.getRect(statistic).top),
        );
        expect(tester.getSize(goal).width, tester.getSize(statistic).width);
        await tap(tester, find.byTooltip('Close'));
      }
      expect(tester.takeException(), isNull);
    },
    variant: platforms,
  );

  testWidgets(
    'Calendar keeps marker geometry and gives freeze precedence over perfect',
    (tester) async {
      await viewport(
        tester,
        windows ? const Size(900, 760) : const Size(350, 700),
        1.3,
      );
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final future = DateTime(2026, 12, 18);
      final tasks = TaskRepository(db, clock: () => today);
      final trackers = TrackerRepository(db, clock: () => today);
      final reviews = ReviewRepository(db, clock: () => today);
      final workspace = ReviewWorkspace(tasks, trackers, reviews);
      await reviews.setMode(ReviewKind.daily, true);
      await tasks.add(today, [const TaskDraft('Today task')]);
      await tasks.complete((await tasks.read()).on(today).single, true);
      await tasks.add(future, [const TaskDraft('Future task')]);
      final selection = CalendarSelection()..select(today, today);
      Future<void> render() async {
        final facts = await workspace.read();
        await tester.pumpWidget(
          MaterialApp(
            theme: obsidian(
              accent,
              false,
              palette: windows ? OdinPalette.light : OdinPalette.dark,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: CalendarPage(
                  selection,
                  today,
                  facts,
                  TaskActions(tasks),
                  workspace,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Finder cell(DateTime day) => find.byKey(ValueKey(('Calendar date', day)));
      Finder mark(DateTime day, IconData icon) =>
          find.descendant(of: cell(day), matching: find.byIcon(icon));
      String markerTooltip() => tester
          .widget<Tooltip>(
            find
                .ancestor(of: cell(today), matching: find.byType(Tooltip))
                .first,
          )
          .message!;
      const flame = Icons.local_fire_department_outlined;
      await render();
      final bounds = tester.getRect(cell(today));
      expect(mark(today, Icons.circle), findsOneWidget);
      expect(mark(today, flame), findsNothing);
      expect(mark(future, Icons.circle), findsOneWidget);
      expect(mark(future, flame), findsNothing);
      await reviews.completeDaily(today);
      await render();
      expect(tester.getRect(cell(today)), bounds);
      final markerSize = tester.getSize(mark(today, flame));
      expect(markerSize, const Size(10, 11));
      expect(tester.widget<Icon>(mark(today, flame)).color, accent);
      expect(markerTooltip(), contains('Perfect day'));
      selection.select(today, future);
      await render();
      final scheme = Theme.of(tester.element(cell(today))).colorScheme;
      expect(tester.widget<Icon>(mark(today, flame)).color, scheme.onPrimary);
      await trackers.setFreezeEnabled(true);
      await trackers.setFreeze(true);
      await render();
      expect(mark(today, Icons.ac_unit), findsOneWidget);
      expect(tester.getSize(mark(today, Icons.ac_unit)), markerSize);
      expect(mark(today, flame), findsNothing);
      expect(markerTooltip(), contains('Perfect day'));
      expect(markerTooltip(), contains('Habits frozen'));
      expect(tester.getRect(cell(today)), bounds);
      expect(tester.takeException(), isNull);
    },
    variant: platforms,
  );

  testWidgets(
    'Tracker type picker preserves keyboard focus and the creation draft',
    (tester) async {
      await viewport(
        tester,
        windows ? const Size(850, 660) : const Size(340, 640),
        1.5,
      );
      addTearDown(tester.view.resetViewInsets);
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final snapshot = await TrackerRepository(db).read();
      TrackerDraft? draft;
      await tester.pumpWidget(
        MaterialApp(
          theme: obsidian(
            accent,
            false,
            palette: windows ? OdinPalette.light : OdinPalette.dark,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    draft = await editTracker(context, snapshot, today),
                child: const Text('Open tracker'),
              ),
            ),
          ),
        ),
      );
      await tap(tester, find.text('Open tracker'));
      final hint = find
          .ancestor(
            of: find.text('Tracker name'),
            matching: find.byType(AnimatedOpacity),
          )
          .first;
      final name = find.byType(TextField).first;
      await tap(tester, find.text('Create tracker'));
      expect(find.text('Enter a tracker name'), findsOneWidget);
      expect(tester.widget<AnimatedOpacity>(hint).opacity, 1);
      await tester.enterText(name, 'training');
      tester.view.viewInsets = const FakeViewPadding(bottom: 245);
      await tester.pumpAndSettle();
      expect(name.hitTestable(), findsOneWidget);
      expect(tester.widget<TextField>(name).decoration?.labelText, isNull);
      expect(tester.widget<AnimatedOpacity>(hint).opacity, 0);
      expect(find.bySemanticsLabel('Tracker name'), findsWidgets);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();

      final type = find.widgetWithText(OutlinedButton, 'Type');
      Finder row(TrackerKind kind) => find.widgetWithText(ListTile, kind.label);
      Future<void> select(TrackerKind kind) async {
        await tap(tester, type);
        await tap(tester, row(kind));
        expect(
          find.descendant(of: type, matching: find.text(kind.label)),
          findsOneWidget,
        );
      }

      await tap(tester, type);
      expect(find.byType(BottomSheet), windows ? findsNothing : findsOneWidget);
      expect(find.text('Tracker type'), findsOneWidget);
      expect(find.byType(ListTile), findsNWidgets(9));
      expect(tester.widget<ListTile>(row(TrackerKind.daily)).selected, isTrue);
      final check = find.descendant(
        of: row(TrackerKind.daily),
        matching: find.byIcon(Icons.check),
      );
      expect(tester.widget<Icon>(check).color, accent);
      final counterIcon =
          tester.widget<ListTile>(row(TrackerKind.counter)).leading as Icon;
      final numericIcon =
          tester.widget<ListTile>(row(TrackerKind.numeric)).leading as Icon;
      expect(numericIcon.icon, Icons.tag);
      expect(counterIcon.icon, isNot(numericIcon.icon));
      await tap(tester, row(TrackerKind.numeric));
      expect(tester.testTextInput.isVisible, isFalse);
      for (final kind in [
        TrackerKind.counter,
        TrackerKind.rating,
        TrackerKind.duration,
        TrackerKind.time,
        TrackerKind.daily,
        TrackerKind.numeric,
      ]) {
        await select(kind);
        expect(tester.widget<TextField>(name).controller?.text, 'training');
      }
      final units = find.byType(DropdownButton<TrackerUnit>);
      await tap(tester, units);
      await tap(tester, find.text('L').hitTestable().last);
      await select(TrackerKind.limit);
      expect(
        tester.widget<DropdownButton<TrackerUnit>>(units).value,
        TrackerUnit.liters,
      );
      await tester.enterText(find.byKey(const ValueKey('daily limit')), '2');
      await select(TrackerKind.minimum);
      expect(find.text('2'), findsOneWidget);
      await select(TrackerKind.weekly);
      expect(
        tester
            .widget<DropdownButton<int>>(find.byType(DropdownButton<int>))
            .value,
        1,
      );
      await tap(tester, type);
      expect(tester.widget<ListTile>(row(TrackerKind.weekly)).selected, isTrue);
      if (windows) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(find.text('Tracker type'), findsNothing);
      expect(find.text('Weekly habit'), findsOneWidget);
      await select(TrackerKind.minimum);
      expect(
        tester.widget<DropdownButton<TrackerUnit>>(units).value,
        TrackerUnit.count,
      );
      await tap(tester, find.text('Create tracker'));
      expect(
        (draft?.title, draft?.kind, draft?.limit),
        ('training', TrackerKind.minimum, 2),
      );
      expect(tester.takeException(), isNull);
    },
    variant: platforms,
  );

  testWidgets(
    'Every existing tracker keeps a fixed type and a non-floating name',
    (tester) async {
      await viewport(
        tester,
        windows ? const Size(850, 650) : const Size(340, 620),
        1.6,
      );
      addTearDown(tester.view.resetViewInsets);
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => today);
      for (final kind in TrackerKind.values) {
        await repo.create(
          TrackerDraft(
            title: 'Existing ${kind.label}',
            kind: kind,
            icon: TrackerIcon.check,
            unit: kind.units.first,
            start: today,
            limit: kind.threshold ? 3 : null,
          ),
        );
      }
      final snapshot = await repo.read();
      for (final tracker in snapshot.trackers) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      editTracker(context, snapshot, today, tracker, repo),
                  child: const Text('Open existing tracker'),
                ),
              ),
            ),
          ),
        );
        await tap(tester, find.text('Open existing tracker'));
        final name = find.byType(TextField).first;
        final hint = find
            .ancestor(
              of: find.text('Tracker name'),
              matching: find.byType(AnimatedOpacity),
            )
            .first;
        expect(tester.widget<TextField>(name).controller?.text, tracker.title);
        expect(tester.widget<TextField>(name).decoration?.labelText, isNull);
        expect(tester.widget<AnimatedOpacity>(hint).opacity, 0);
        expect(find.widgetWithText(OutlinedButton, 'Type'), findsNothing);
        await tester.enterText(name, '');
        tester.view.viewInsets = const FakeViewPadding(bottom: 245);
        await tester.pumpAndSettle();
        expect(name.hitTestable(), findsOneWidget, reason: tracker.kind.label);
        final field = tester.getRect(name);
        final viewport = tester.getRect(find.byType(SingleChildScrollView));
        expect(field.top, greaterThanOrEqualTo(viewport.top));
        expect(field.bottom, lessThanOrEqualTo(viewport.bottom));
        expect(tester.widget<AnimatedOpacity>(hint).opacity, 1);
        await tester.enterText(name, 'still editable');
        await tester.pumpAndSettle();
        expect(tester.widget<AnimatedOpacity>(hint).opacity, 0);
        await tap(tester, find.text('Cancel'));
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      expect(
        (await repo.read()).trackers.map((item) => item.title),
        snapshot.trackers.map((item) => item.title),
      );
    },
    variant: platforms,
  );
}
