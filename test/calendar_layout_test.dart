import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

void main() {
  testWidgets(
    'Calendar keeps square dates through four, five and six weeks and shows every task in a short selection',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final today = DateTime(2021, 2, 1);
      final tasks = TaskRepository(db, clock: () => today);
      await tasks.add(today, [
        for (var index = 1; index <= 6; index++) TaskDraft('Task $index'),
      ]);
      await tasks.complete((await tasks.read()).on(today).last, true);
      await tester.pumpWidget(
        OdinApp(
          today: today,
          environment: Environment.production,
          tasks: tasks,
          trackers: TrackerRepository(db, clock: () => today),
          preferences: const {},
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.widgetWithText(ListTile, 'Calendar'));
      final table = find.byType(Table);
      Finder cell(DateTime day) => find.byKey(ValueKey(('Calendar date', day)));
      expect(tester.widget<Table>(table).children, hasLength(5));
      expect(tester.getSize(cell(today)), const Size(52, 52));
      expect(
        tester.getTopLeft(cell(today)).dy,
        tester.getTopLeft(cell(DateTime(2021, 2, 2))).dy,
      );
      expect(find.text('Day overview'), findsNothing);
      expect(find.text('Task 6'), findsOneWidget);
      expect(find.byTooltip('Select tasks'), findsNothing);
      expect(find.text('Show more'), findsNothing);

      Future<void> checkRangeBounds(DateTime first) async {
        final start = tester.getRect(cell(first));
        final end = cell(DateTime(first.year, first.month, 4));
        final endBounds = tester.getRect(end);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.tap(end);
        await tester.pumpAndSettle();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        expect(tester.getRect(cell(first)), start);
        expect(tester.getRect(end), endBounds);
        expect(find.text('View details'), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(tester.getRect(cell(first)), start);
        expect(tester.getRect(end), endBounds);
      }

      await tester.ensureVisible(table);
      await tester.pumpAndSettle();
      await checkRangeBounds(today);
      await tap(find.byTooltip('Next month'));
      expect(tester.widget<Table>(table).children, hasLength(6));
      await tap(find.byTooltip('Next month'));
      await tap(find.byTooltip('Next month'));
      expect(tester.widget<Table>(table).children, hasLength(7));
      expect(tester.getSize(cell(DateTime(2021, 5))), const Size(52, 52));
      expect(find.text('Task 6'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
