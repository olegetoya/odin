import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

void main() {
  testWidgets(
    'Both Freeze buttons use the same period and Settings can end and disable it',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final day = DateTime(2026, 12, 8);
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final tasks = TaskRepository(db, clock: () => day);
      final trackers = TrackerRepository(db, clock: () => day);
      await tasks.add(day, [const TaskDraft('Still planned')]);
      await tester.pumpWidget(
        OdinApp(
          today: day,
          environment: Environment.production,
          tasks: tasks,
          trackers: trackers,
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

      expect(find.byTooltip('Day actions'), findsNothing);
      await tap(find.byTooltip('Start Streak Freeze'));
      await tap(find.widgetWithText(FilledButton, 'Start freeze'));
      expect(find.text('Frozen'), findsOneWidget);
      expect(find.text('Still planned'), findsOneWidget);
      await tap(find.widgetWithText(NavigationDestination, 'Trackers'));
      expect(find.text('Frozen'), findsOneWidget);
      await tap(find.byTooltip('End Streak Freeze'));
      await tap(find.widgetWithText(FilledButton, 'End freeze'));
      expect(find.text('Freeze'), findsOneWidget);
      await tap(find.byTooltip('Start Streak Freeze'));
      await tap(find.widgetWithText(FilledButton, 'Start freeze'));
      await tap(find.byTooltip('Settings'));
      await tap(find.text('Enable Streak Freeze'));
      await tap(find.text('End and disable'));
      await tap(find.byTooltip('Back to Today'));
      expect(find.byTooltip('Start Streak Freeze'), findsNothing);
      expect(find.text('Still planned'), findsOneWidget);
      await tap(find.widgetWithText(NavigationDestination, 'Trackers'));
      expect(find.byTooltip('Start Streak Freeze'), findsNothing);
      final snapshot = await trackers.read();
      expect(snapshot.activeFreeze(day), isNull);
      expect(snapshot.conditions(day).frozen, isFalse);
      expect(snapshot.conditions(DateTime(2026, 12, 9)).frozen, isFalse);
    },
  );
}
