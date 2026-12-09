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
    'Freeze menu keeps the task plan visible and preserves same-day protection',
    (tester) async {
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

      await tap(find.byTooltip('Day actions'));
      expect(find.text('Set rest day'), findsNothing);
      await tap(find.text('Start Streak Freeze'));
      await tap(find.widgetWithText(FilledButton, 'Start freeze'));
      expect(find.text('Streak Freeze active'), findsOneWidget);
      expect(find.text('Still planned'), findsOneWidget);
      await tap(find.byTooltip('Day actions'));
      await tap(find.text('End Streak Freeze'));
      await tap(find.widgetWithText(FilledButton, 'End freeze'));
      final snapshot = await trackers.read();
      expect(snapshot.freezeActive, isFalse);
      expect(snapshot.conditions(day).frozen, isTrue);
      expect(snapshot.conditions(DateTime(2026, 12, 9)).frozen, isFalse);
    },
  );
}
