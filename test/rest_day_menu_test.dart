import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

void main() {
  testWidgets(
    'Date menus assign, change and cancel rest without editing past days',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final yesterday = DateTime(2026, 12, 7);
      final today = DateTime(2026, 12, 8);
      final tomorrow = DateTime(2026, 12, 9);
      var clock = yesterday;
      final trackers = TrackerRepository(db, clock: () => clock);
      await trackers.setRest(yesterday, RestScope.tasks);
      clock = today;
      await tester.pumpWidget(
        OdinApp(
          today: today,
          environment: Environment.production,
          tasks: TaskRepository(db),
          trackers: trackers,
          preferences: const {},
          save: (_, _) async {},
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> setRest(String scope) async {
        await tap(find.byTooltip('Day actions'));
        await tap(find.text('Set rest day'));
        await tap(find.text(scope));
      }

      Future<void> select(String date) => tap(
        find.descendant(of: find.byType(Table), matching: find.text(date)),
      );

      await setRest('Tasks only');
      expect(find.text('Rest from tasks'), findsOneWidget);
      expect(
        (await trackers.read()).conditions(today).dailyHabitsExcused,
        isFalse,
      );

      await tap(find.text('Calendar'));
      expect(find.text('Rest from tasks'), findsOneWidget);
      await setRest('Tasks & habits');
      expect(find.text('Rest from tasks and habits'), findsOneWidget);
      expect(
        (await trackers.read()).conditions(today).dailyHabitsExcused,
        isTrue,
      );

      await select('9');
      await setRest('Tasks only');
      expect(
        (await trackers.read()).conditions(tomorrow).rest,
        RestScope.tasks,
      );
      await tap(find.byTooltip('Day actions'));
      await tap(find.text('Cancel rest day'));
      expect(find.text('Rest from tasks'), findsNothing);
      expect((await trackers.read()).conditions(tomorrow).rest, isNull);
      await tap(find.text('Undo'));
      expect(find.text('Rest from tasks'), findsOneWidget);

      await select('7');
      expect(find.text('Rest from tasks'), findsOneWidget);
      await tap(find.byTooltip('Day actions'));
      final restActions = tester.widgetList<PopupMenuItem>(
        find.byWidgetPredicate((widget) => widget is PopupMenuItem),
      );
      expect(restActions, hasLength(2));
      expect(restActions.every((item) => !item.enabled), isTrue);
      expect(
        (await trackers.read()).conditions(yesterday).rest,
        RestScope.tasks,
      );
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();

      await tap(find.text('Today'));
      expect(find.text('Rest from tasks and habits'), findsOneWidget);
      await tap(find.byTooltip('Day actions'));
      await tap(find.text('Cancel rest day'));
      expect((await trackers.read()).conditions(today).rest, isNull);
      expect(find.text('Rest from tasks and habits'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
