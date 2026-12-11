import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/layout.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/app/time_editor.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/tasks/task_series.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

final today = DateTime(2026, 8, 10);

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Android pins one aligned header per page at 343 px and 130% text',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(343, 800));
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await tester.pumpWidget(
        OdinApp(
          today: today,
          environment: Environment.production,
          tasks: TaskRepository(db),
          trackers: TrackerRepository(db),
          preferences: const {'date_format': 4},
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();
      final header = find.byKey(const ValueKey('ODIN page header'));
      final workspace = find.byKey(OdinWorkspace.contentKey);
      for (final (index, label) in [
        '10 Aug 2026',
        '',
        'Add tracker',
        'Add widget',
        'Add goal',
      ].indexed) {
        final destination = find.byType(NavigationDestination).at(index);
        await tap(tester, destination);
        final tune = find.descendant(
          of: header,
          matching: find.byIcon(Icons.tune),
        );
        final settings = find.byTooltip('Settings');
        expect(tune, findsOneWidget);
        expect(settings, findsOneWidget);
        expect(
          tester.getRect(tune).right,
          lessThan(tester.getRect(settings).left),
        );
        expect(tester.getRect(header).left, tester.getRect(workspace).left);
        expect(tester.getRect(header).right, tester.getRect(workspace).right);
        expect(tester.widget<Container>(header).decoration, isNull);
        expect(
          tester.getRect(workspace).top - tester.getRect(header).bottom,
          OdinLayout.gap / 2,
        );
        expect(
          find.descendant(of: header, matching: find.text(destinations[index])),
          findsNothing,
        );
        if (label.isNotEmpty) {
          final leading = find.text(label);
          expect(leading, findsOneWidget);
          expect(
            tester.getRect(leading).right,
            lessThan(tester.getRect(tune).left),
          );
        }
      }
      await tap(tester, find.byTooltip('Settings'));
      expect(find.text('Appearance'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Calendar edits stay draft, persist across dates and restore the month layout',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repository = TaskRepository(db, clock: () => today);
      final trackers = TrackerRepository(db);
      await repository.saveSeries(
        RepeatRule(RepeatPattern.daily, DateTime(2026, 9), count: 2),
        const TaskDraft('Future series'),
      );
      Future<void> start() async {
        await tester.pumpWidget(
          OdinApp(
            key: UniqueKey(),
            today: today,
            environment: Environment.production,
            tasks: repository,
            trackers: trackers,
            preferences: const {},
            save: db.save,
          ),
        );
        await tester.pumpAndSettle();
        await tap(tester, find.byType(NavigationDestination).at(1));
      }

      final month = find.byKey(const ValueKey('Calendar month'));
      final table = find.descendant(of: month, matching: find.byType(Table));
      final date = find.descendant(of: table, matching: find.text('10'));
      await start();
      final size = tester.getSize(date);
      expect(find.byTooltip('Month actions'), findsNothing);
      final series = find.byTooltip('Repeating tasks');
      await tap(tester, series);
      expect(find.text('Future series'), findsOneWidget);
      expect(find.byTooltip('Manage Future series'), findsOneWidget);
      await tap(tester, find.text('Close'));
      await tap(tester, find.byTooltip('Customize Calendar'));
      await tap(tester, find.byTooltip('Customize Month'));
      await tap(tester, find.text('Hide panel'));
      expect(month, findsNothing);
      await tap(tester, find.text('Add standard panel'));
      await tap(tester, find.text('Month'));
      expect(month, findsOneWidget);
      await tap(tester, find.byTooltip('Customize Tasks'));
      await tap(tester, find.text('Hide panel'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Tasks'), findsOneWidget);
      await tap(tester, find.byTooltip('Customize Calendar'));
      await tap(tester, find.byTooltip('Customize Tasks'));
      await tap(tester, find.text('Hide panel'));
      await tap(tester, find.text('Done'));
      expect(find.text('Tasks'), findsNothing);
      await tap(tester, find.byTooltip('Next month'));
      expect(find.text('Tasks'), findsNothing);
      expect(tester.getSize(date), size);
      await start();
      expect(find.text('Tasks'), findsNothing);
      await tap(tester, find.byTooltip('Customize Calendar'));
      await tap(tester, find.byTooltip('Customize Month'));
      await tap(tester, find.text('Hide panel'));
      await tap(tester, find.text('Done'));
      await start();
      expect(month, findsNothing);
      await tap(tester, find.byTooltip('Customize Calendar'));
      await tap(tester, find.text('Reset to default'));
      await tap(tester, find.text('Done'));
      expect(find.text('Tasks'), findsOneWidget);
      expect(month, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    '12-hour time editor accepts noon and midnight with the keyboard open',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(343, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(tester.view.resetViewInsets);
      final results = <TimeOfDay?>[];
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  results.add(
                    await pickOdinTime(
                      context: context,
                      initialTime: const TimeOfDay(hour: 14, minute: 5),
                    ),
                  );
                },
                child: const Text('Open clock'),
              ),
            ),
          ),
        ),
      );
      final hours = find.byKey(const ValueKey('time-hour-input'));
      final minutes = find.byKey(const ValueKey('time-minute-input'));
      final clock = find.byKey(const ValueKey('time-clock-dial'));
      for (final (period, hour) in [('PM', 12), ('AM', 0)]) {
        await tap(tester, find.text('Open clock'));
        expect(tester.testTextInput.isVisible, isFalse);
        expect(clock, findsOneWidget);
        await tester.enterText(hours, '12');
        await tester.enterText(hours, '13');
        await tester.pump();
        expect(tester.widget<TextField>(hours).controller!.text, '12');
        expect(
          find.textContaining('Hours must be between 01 and 12.'),
          findsOneWidget,
        );
        await tester.enterText(hours, '11');
        await tester.enterText(hours, '12');
        await tester.enterText(minutes, '60');
        await tap(tester, find.widgetWithText(FilledButton, 'OK'));
        expect(
          find.textContaining('Minutes must be between 00 and 59.'),
          findsOneWidget,
        );
        await tester.enterText(minutes, '00');
        await tap(tester, find.text(period));
        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await tester.pumpAndSettle();
        await tap(tester, find.widgetWithText(FilledButton, 'OK'));
        expect(results.last, TimeOfDay(hour: hour, minute: 0));
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
