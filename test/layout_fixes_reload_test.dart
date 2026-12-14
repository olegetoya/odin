import 'dart:async';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/app/adaptive_card_layout.dart';
import 'package:odin/features/goals/goal.dart';
import 'package:odin/features/goals/goal_repository.dart';
import 'package:odin/features/insights/analytics_widget.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

class _SlowGoalRead extends QueryInterceptor {
  final release = Completer<void>();
  int goalWrites = 0;
  int committedGoalWrites = 0;
  final _outer = <TransactionExecutor>{};

  @override
  TransactionExecutor beginTransaction(QueryExecutor parent) {
    final transaction = super.beginTransaction(parent);
    if (parent is! TransactionExecutor) _outer.add(transaction);
    return transaction;
  }

  @override
  Future<void> commitTransaction(TransactionExecutor inner) async {
    await super.commitTransaction(inner);
    if (_outer.remove(inner)) committedGoalWrites = goalWrites;
  }

  bool intercepted = false;

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    await super.runCustom(executor, statement, args);
    if (args.firstOrNull == 'goals.placements.android') goalWrites++;
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    if (goalWrites > committedGoalWrites &&
        !intercepted &&
        executor is TransactionExecutor &&
        statement.startsWith('SELECT data FROM goals ORDER BY')) {
      intercepted = true;
      await release.future;
    }
    return super.runSelect(executor, statement, args);
  }
}

void main() {
  testWidgets(
    'Statistics Done can immediately reenter after a delayed goal read',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final reads = _SlowGoalRead();
      final db = OdinDatabase(NativeDatabase.memory().interceptWith(reads));
      addTearDown(db.close);
      final today = DateTime(2026, 12, 14);
      final tasks = TaskRepository(db);
      await tasks.add(today, [const TaskDraft('Scheduled task')]);
      final goals = GoalRepository(db);
      for (final (id, title) in [
        ('one', 'First goal'),
        ('two', 'Second goal'),
      ]) {
        await goals.save(
          Goal(
            id: id,
            title: title,
            sourceId: GeneralSource.tasks.id,
            measure: WidgetMeasure.total,
            start: today,
            target: 3,
          ),
        );
      }
      await tester.pumpWidget(
        OdinApp(
          today: today,
          environment: Environment.production,
          tasks: tasks,
          trackers: TrackerRepository(db),
          preferences: const {},
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Statistics'));
      await tap(find.byTooltip('Customize Statistics'));
      await tap(find.text('Done'));
      expect(reads.goalWrites, 0);
      await tap(find.byTooltip('Customize Statistics'));
      final first = find.byKey(
        const ValueKey((kind: CardKind.goal, value: 'one')),
      );
      final second = find.byKey(
        const ValueKey((kind: CardKind.goal, value: 'two')),
      );
      final drag = await tester.startGesture(tester.getCenter(first));
      await drag.moveTo(tester.getCenter(second));
      await drag.up();
      await tester.pumpAndSettle();
      await tap(find.text('Done'));
      reads.release.complete();
      expect(reads.goalWrites, 1);
      expect(reads.intercepted, isFalse);
      expect((await goals.placements(false)).map((item) => item.id), [
        'two',
        'one',
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Could not load goals. Retry'), findsNothing);
      await tap(find.byTooltip('Customize Statistics'));
      expect(find.text('Done'), findsOneWidget);
      await tap(find.text('Cancel'));
      await tap(find.byTooltip('Customize Statistics'));
      await tap(find.text('Reset to default'));
      await tap(find.text('Done'));
      await tap(find.text('Undo'));
      expect((await goals.placements(false)).map((item) => item.id), [
        'two',
        'one',
      ]);
      await tap(find.byTooltip('Customize Statistics'));
      expect(find.text('Done'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
