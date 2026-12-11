import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/completion_checkbox.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/today/dashboard.dart';
import 'package:odin/features/today/dashboard_layout.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

final today = DateTime(2026, 12, 9);
Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Mobile summary shares complete, incomplete, partial and empty tracks',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await DashboardLayout.save(db, [
        (panel: DashboardPanel.summary, width: PanelWidth.full),
      ]);
      final repo = TaskRepository(db, clock: () => today);
      await tester.pumpWidget(
        OdinApp(
          today: today,
          environment: Environment.production,
          tasks: repo,
          trackers: TrackerRepository(db),
          preferences: const {},
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();
      final panel = find.byType(Summary);
      final bars = find.descendant(
        of: panel,
        matching: find.byType(LinearProgressIndicator),
      );
      expect(
        find.descendant(of: panel, matching: find.text('N/A')),
        findsNWidgets(2),
      );
      expect(bars, findsNothing);
      await repo.add(today, [const TaskDraft('One'), const TaskDraft('Two')]);
      await tester.pumpAndSettle();
      Iterable<double?> values() =>
          tester.widgetList<LinearProgressIndicator>(bars).map((w) => w.value);
      expect(values(), [0, 0]);
      expect(tester.getTopLeft(bars.first).dy, tester.getTopLeft(bars.last).dy);
      final items = (await repo.read()).on(today);
      await repo.complete(items.first, true);
      await tester.pumpAndSettle();
      expect(values(), [.5, .5]);
      await repo.complete(items.last, true);
      await tester.pumpAndSettle();
      expect(values(), [1, 1]);
      expect(find.text('2 / 2 tasks'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('Checkbox style persists and only affects completion controls', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(340, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskRepository(db, clock: () => today);
    await repo.add(today, [const TaskDraft('Task')]);
    Future<void> start() async {
      await tester.pumpWidget(
        OdinApp(
          key: UniqueKey(),
          today: today,
          environment: Environment.production,
          tasks: repo,
          trackers: TrackerRepository(db),
          preferences: await db.preferences(),
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();
    }

    await db.save(completionStylePreference, 999);
    await start();
    Finder checkbox() => find.descendant(
      of: find.byType(CompletionCheckbox),
      matching: find.byType(Checkbox),
    );
    CheckboxThemeData theme() => CheckboxTheme.of(tester.element(checkbox()));
    expect(theme().shape, isNull);
    for (final style in CompletionStyle.values) {
      await tap(tester, find.byTooltip('Settings'));
      await tap(tester, find.byKey(const ValueKey('Checkbox style picker')));
      final option = find.widgetWithText(ListTile, style.label);
      await tap(tester, option);
      expect(find.widgetWithText(TextButton, style.label), findsOneWidget);
      expect((await db.preferences())[completionStylePreference], style.index);
      await tap(tester, find.byTooltip('Back to Today'));
      if (style == CompletionStyle.classic) {
        expect(theme().shape, isNull);
      } else if (style == CompletionStyle.round) {
        expect(theme().shape, isA<CircleBorder>());
      } else {
        expect(
          theme().fillColor?.resolve({WidgetState.selected}),
          Colors.transparent,
        );
        final side = theme().side! as WidgetStateBorderSide;
        expect(
          side.resolve({WidgetState.selected})?.width,
          style == CompletionStyle.minimal ? 0 : 2,
        );
      }
    }
    await start();
    expect(
      theme().fillColor?.resolve({WidgetState.selected}),
      Colors.transparent,
    );
    await tap(tester, find.text('Task'));
    await tap(tester, find.text('Set start time'));
    await tap(tester, find.text('OK'));
    final reminder = find.widgetWithText(CheckboxListTile, 'Reminder');
    final systemCheck = find.descendant(
      of: reminder,
      matching: find.byType(Checkbox),
    );
    expect(CheckboxTheme.of(tester.element(systemCheck)).shape, isNull);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  testWidgets(
    'One clear action removes End before Start and keeps changes in the draft',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TaskRepository(db, clock: () => today);
      await repo.add(today, [
        const TaskDraft(
          'Night task',
          startMinute: 1380,
          endMinute: 60,
          endsNextDay: true,
          reminderMinutes: 15,
        ),
      ]);
      await tester.pumpWidget(
        OdinApp(
          today: today,
          environment: Environment.production,
          tasks: repo,
          trackers: TrackerRepository(db, clock: () => today),
          preferences: const {},
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('Night task'));
      final clearEnd = find.byTooltip('Clear end time');
      final clearStart = find.byTooltip('Clear start time');
      final nextDay = find.widgetWithText(CheckboxListTile, 'Ends next day');
      final reminder = find.widgetWithText(CheckboxListTile, 'Reminder');
      expect(clearStart, findsNothing);
      expect(tester.widget<CheckboxListTile>(nextDay).value, isTrue);
      await tap(tester, clearEnd);
      expect(nextDay, findsNothing);
      expect(tester.widget<CheckboxListTile>(reminder).value, isTrue);
      await tap(tester, clearStart);
      expect(reminder, findsNothing);
      expect(find.text('Set start time'), findsOneWidget);
      final persisted = (await repo.read()).on(today).single.draft;
      expect(
        (persisted.startMinute, persisted.endMinute, persisted.reminderMinutes),
        (1380, 60, 15),
      );
      await tap(tester, find.text('Cancel'));
      expect((await repo.read()).on(today).single.draft.endsNextDay, isTrue);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
