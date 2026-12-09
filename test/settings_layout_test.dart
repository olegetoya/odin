import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/settings/settings_section.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

void main() {
  testWidgets(
    'Settings disclosure and disabled reminders preserve preferences',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(350, 720);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db.save('review_reminder_daily', 1);
      await db.save('review_reminder_weeklyReview', 1);
      await db.save('review_reminder_gentle', 0);
      await db.save('review_gentle_days', 5);
      final today = DateTime(2026, 12, 10);
      await tester.pumpWidget(
        OdinApp(
          today: today,
          environment: Environment.production,
          tasks: TaskRepository(db, clock: () => today),
          trackers: TrackerRepository(db, clock: () => today),
          preferences: await db.preferences(),
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Finder section(String title) => find
          .ancestor(
            of: find.text(title),
            matching: find.byType(SettingsSection),
          )
          .first;
      Finder more(String title) => find.descendant(
        of: section(title),
        matching: find.text('More settings'),
      );
      Finder row(String title) => find.widgetWithText(SwitchListTile, title);
      SwitchListTile toggle(String title) =>
          tester.widget<SwitchListTile>(row(title));

      await tap(find.byTooltip('Settings'));
      final close = find.byTooltip('Back to Today');
      final header = tester.getRect(close);
      await tap(more('Appearance'));
      await tap(more('Notifications & reminders'));
      expect(tester.getRect(close), header);
      expect(find.text('Show less'), findsNWidgets(2));
      expect(find.text('Late review cutoff'), findsNothing);
      expect(
        find.text(
          'Enable Daily Review in Planning & reviews to use this reminder.',
        ),
        findsNWidgets(3),
      );
      expect(
        find.text(
          'Enable Weekly Review in Planning & reviews to use this reminder.',
        ),
        findsOneWidget,
      );
      for (final name in [
        'Daily review reminder',
        'Weekly review reminder',
        'Gentle reminders',
      ]) {
        expect(toggle(name).onChanged, isNull);
        expect(toggle(name).value, isFalse);
      }
      await tap(row('Weekly planning'));
      expect((await db.preferences())['review_reminder_weeklyPlanning'], 0);
      await tap(row('Daily Review'));
      await tap(row('Weekly Review'));
      expect(toggle('Daily review reminder').value, isTrue);
      expect(toggle('Weekly review reminder').value, isTrue);
      expect(toggle('Gentle reminders').value, isFalse);
      expect(
        find.text('Enable Gentle reminders to use this threshold.'),
        findsOneWidget,
      );
      await tap(more('Planning & reviews'));
      expect(find.text('Late review cutoff'), findsOneWidget);
      expect(tester.getRect(close), header);
      await tester.tap(close);
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Settings'));
      expect(find.text('Show less'), findsNothing);
      expect((await db.preferences())['review_gentle_days'], 5);
      expect(toggle('Daily review reminder').value, isTrue);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
