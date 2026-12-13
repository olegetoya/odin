import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

void main() {
  testWidgets(
    'Mobile tracker creation, Today, Calendar, freeze and archive share SQLite state',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final today = DateTime(2026, 12, 8);
      final repository = TrackerRepository(db, clock: () => today);
      await tester.pumpWidget(
        OdinApp(
          today: today,
          environment: Environment.production,
          tasks: TaskRepository(db),
          trackers: repository,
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

      Finder check() => find.byWidgetPredicate(
        (widget) =>
            widget is Checkbox && widget.semanticLabel == 'Complete Read',
      );

      await tap(find.text('Trackers'));
      await tap(find.text('Add tracker'));
      await tester.enterText(find.byType(TextFormField).first, 'Read');
      await tap(find.text('Create tracker'));
      expect(find.text('Undo'), findsNothing);

      await tap(find.text('Today'));
      await tap(check());
      expect(tester.widget<Checkbox>(check()).value, isTrue);
      expect(find.bySemanticsLabel(RegExp(r'Streak 1 days')), findsOneWidget);
      await tap(find.text('Calendar'));
      expect(check(), findsNothing);
      await tap(find.text('Trackers'));
      expect(tester.widget<Checkbox>(check()).value, isTrue);
      await tap(check());
      expect(tester.widget<Checkbox>(check()).value, isFalse);
      expect(find.text('Undo'), findsNothing);
      await tap(check());

      await tap(find.text('Calendar'));
      await tap(find.byTooltip('Day actions'));
      expect(find.text('Set rest day'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tap(find.byType(NavigationDestination).at(0));
      await tap(find.byTooltip('Start Streak Freeze'));
      await tester.enterText(find.byType(TextField), '休息 · Отдых');
      await tap(find.text('Start freeze'));
      expect((await repository.read()).activeFreeze(today), isNotNull);
      expect((await repository.read()).illness.single.reason, '休息 · Отдых');
      await tap(find.byTooltip('End Streak Freeze'));
      await tap(find.text('End freeze'));
      expect((await repository.read()).activeFreeze(today), isNull);
      expect(find.text('Undo'), findsNothing);

      await tap(find.byType(NavigationDestination).at(2));
      await tap(find.byTooltip('Manage Read'));
      await tap(find.text('Archive'));
      expect(find.text('No active trackers.'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
      await tap(find.text('Show archived'));
      await tap(find.byTooltip('History'));
      final historyCheck = find.byWidgetPredicate(
        (widget) =>
            widget is Checkbox &&
            (widget.semanticLabel?.startsWith('Complete Read,') ?? false),
      );
      expect(tester.widget<Checkbox>(historyCheck).value, isTrue);
      await tap(find.text('Close'));
      expect(find.text('No active trackers.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
