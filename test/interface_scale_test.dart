import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/interface_scale.dart';
import 'package:odin/app/layout.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/goals/goal.dart';
import 'package:odin/features/goals/goal_repository.dart';
import 'package:odin/features/insights/analytics_widget.dart';
import 'package:odin/features/insights/charts.dart';
import 'package:odin/features/settings/settings_section.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/today/dashboard_layout.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_card.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

void main() {
  testWidgets(
    'Scale reflows the app, preserves dashboard settings and survives relaunch',
    (tester) async {
      final windows = OdinLayout.windows;
      final size = windows ? const Size(1084, 611) : const Size(343, 720);
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = size * 2;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      if (!windows) await db.save(interfaceScalePreference, 105);
      final today = DateTime(2026, 12, 12);
      final tasks = TaskRepository(db, clock: () => today);
      final trackers = TrackerRepository(db, clock: () => today);
      await tasks.add(today, const [TaskDraft('Read a chapter')]);
      await trackers.create(
        TrackerDraft(
          title: 'Focus timer',
          kind: TrackerKind.duration,
          icon: TrackerIcon.values.first,
          unit: TrackerUnit.minutes,
          start: today,
        ),
      );
      await GoalRepository(db).save(
        Goal(
          id: 'scale-goal',
          title: 'Read every day',
          sourceId: GeneralSource.tasks.id,
          measure: WidgetMeasure.total,
          start: DateTime(2026, 12, 1),
          target: 20,
        ),
        windows: windows,
        todayPin: false,
        place: true,
      );
      const tiles = [
        (panel: DashboardPanel.trackers, width: PanelWidth.wide),
        (panel: DashboardPanel.tasks, width: PanelWidth.single),
      ];
      await DashboardLayout.save(db, tiles);

      Future<void> start() async {
        await tester.pumpWidget(
          OdinApp(
            key: UniqueKey(),
            today: today,
            environment: Environment.development,
            tasks: tasks,
            trackers: trackers,
            preferences: await db.preferences(),
            save: db.save,
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> openPage(int index) => tap(
        find.byType(NavigationBar).evaluate().isEmpty
            ? find.widgetWithText(ListTile, destinations[index])
            : find.byType(NavigationDestination).at(index),
      );

      Future<void> openSettings() => tap(
        find.byType(NavigationBar).evaluate().isEmpty
            ? find.widgetWithText(ListTile, 'Settings')
            : find.byTooltip('Settings'),
      );

      final picker = find.descendant(
        of: find.widgetWithText(SettingRow, 'Interface scale'),
        matching: find.byType(DropdownButton<int>),
      );
      Future<void> choose(String label) async {
        await tap(picker);
        await tap(find.text(label).last);
      }

      Future<void> shortcut(
        LogicalKeyboardKey key, {
        bool shift = false,
      }) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(key);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      final header = find.byKey(const ValueKey('ODIN page header'));
      MediaQueryData metrics() => MediaQuery.of(tester.element(header));
      await start();
      final baseline = metrics();
      expect(baseline.size, size);
      if (windows) {
        await shortcut(LogicalKeyboardKey.equal);
        expect((await db.preferences())[interfaceScalePreference], 105);
        await shortcut(LogicalKeyboardKey.digit0);
      }
      await openSettings();
      final factor = windows ? maximumInterfaceScale / 100 : 1.0;
      if (windows) {
        expect(find.text('System default'), findsOneWidget);
        await choose('$minimumInterfaceScale%');
        expect(metrics().size.width, closeTo(size.width / .75, .01));
        await shortcut(LogicalKeyboardKey.minus);
        expect(find.text('75%'), findsOneWidget);
        await shortcut(LogicalKeyboardKey.numpadAdd);
        expect(find.text('80%'), findsOneWidget);
        await shortcut(LogicalKeyboardKey.digit0);
        expect(find.text('System default'), findsOneWidget);
        await shortcut(LogicalKeyboardKey.equal, shift: true);
        expect(find.text('105%'), findsOneWidget);
        await shortcut(LogicalKeyboardKey.numpadSubtract);
        expect(find.text('100%'), findsOneWidget);
        await choose('$maximumInterfaceScale%');
      } else {
        expect(find.text('Interface scale'), findsNothing);
        expect(metrics().size, baseline.size);
      }
      expect(metrics().size.width, closeTo(size.width / factor, .01));
      expect(metrics().devicePixelRatio, closeTo(2 * factor, .01));
      expect(metrics().textScaler.scale(16), baseline.textScaler.scale(16));
      expect(
        (await db.preferences())[interfaceScalePreference],
        windows ? maximumInterfaceScale : 105,
      );
      await tap(find.byTooltip('Back to Today'));

      await start();
      expect(metrics().size.width, closeTo(size.width / factor, .01));
      expect(find.text('Focus timer'), findsOneWidget);
      await openPage(1);
      expect(find.byKey(const ValueKey('Calendar month')), findsOneWidget);
      await openPage(2);
      expect(find.text('Focus timer'), findsOneWidget);
      if (!windows) {
        expect(
          tester
              .widget<TrackerCard>(
                find.ancestor(
                  of: find.text('Focus timer'),
                  matching: find.byType(TrackerCard),
                ),
              )
              .actionsBelow,
          isFalse,
        );
      }
      await tap(find.byKey(const ValueKey('tracker-time-holder')));
      expect(find.text('Save').hitTestable(), findsOneWidget);
      await tap(find.text('Cancel'));
      await openPage(3);
      expect(find.text('Read every day'), findsOneWidget);
      expect(find.text('Completed tasks'), findsOneWidget);
      final chart = find.byType(DataChart);
      await tester.ensureVisible(chart);
      await tester.pumpAndSettle();
      await tester.tapAt(
        tester.getTopLeft(chart) + const Offset(120, 35) * factor,
      );
      await tester.pumpAndSettle();
      final tooltip = find.byKey(const ValueKey('chart-tooltip'));
      expect(tester.getRect(tooltip).right, lessThanOrEqualTo(size.width));
      await tap(find.widgetWithText(OutlinedButton, 'Add'));
      expect(find.text('Statistic'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await openPage(0);

      await tap(find.byTooltip('Add task'));
      await tester.enterText(find.byType(TextField).first, 'A draft at scale');
      if (windows) {
        await shortcut(LogicalKeyboardKey.numpad0);
        expect(metrics().size, baseline.size);
        expect(find.text('A draft at scale'), findsOneWidget);
      } else {
        tester.view.viewInsets = const FakeViewPadding(bottom: 480);
        await tester.pumpAndSettle();
        final dialog = tester.element(find.byType(AlertDialog).first);
        expect(
          MediaQuery.viewInsetsOf(dialog).bottom,
          closeTo(240 / factor, .01),
        );
      }
      await tap(find.text('Cancel').last);
      await openSettings();
      if (windows) await choose('System default');
      expect(metrics().size, baseline.size);
      expect(await DashboardLayout.load(db, windows: windows), tiles);
      expect(
        (await db.preferences())[interfaceScalePreference],
        windows ? systemInterfaceScale : 105,
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );
}
