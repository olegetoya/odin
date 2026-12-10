import 'dart:math' as math;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/layout.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/today/dashboard.dart';
import 'package:odin/features/today/dashboard_layout.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

void main() {
  testWidgets(
    'All Windows pages center within the workspace and Today caps its weeks',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final today = DateTime(2026, 12, 9);
      await tester.binding.setSurfaceSize(const Size(1100, 1000));
      await tester.pumpWidget(
        OdinApp(
          today: today,
          environment: Environment.production,
          tasks: TaskRepository(db),
          trackers: TrackerRepository(db),
          preferences: const {},
          save: db.save,
        ),
      );
      await tester.pumpAndSettle();
      final workspace = find.byKey(OdinWorkspace.contentKey);
      final board = find.byType(ActivityBoard);
      final cells = find.descendant(
        of: board,
        matching: find.byWidgetPredicate(
          (w) => w is SizedBox && w.key is ValueKey<DateTime>,
        ),
      );
      final current = find.descendant(
        of: board,
        matching: find.byKey(ValueKey(today)),
      );
      final summary = find.byKey(const ValueKey(DashboardPanel.summary));
      final cellSize = tester.getSize(current);
      final weeks = <int>[];
      for (final windowWidth in [1100.0, 1280.0, 1600.0, 1920.0, 2560.0]) {
        await tester.binding.setSurfaceSize(Size(windowWidth, 1000));
        await tester.pumpAndSettle();
        final available =
            windowWidth - OdinLayout.sidebarWidth - 2 * OdinLayout.desktopInset;
        final expectedWidth = math.min(available, OdinLayout.workspaceMaxWidth);
        final rect = tester.getRect(workspace);
        expect(rect.width, expectedWidth);
        expect(rect.center.dx, (windowWidth + OdinLayout.sidebarWidth) / 2);
        expect(tester.getSize(summary).width, 230);
        expect(tester.getSize(current), cellSize);
        expect(
          tester.getRect(current).right,
          closeTo(tester.getRect(board).right - 19, .01),
        );
        weeks.add(cells.evaluate().length ~/ 7);
      }
      expect(weeks[1], greaterThan(weeks[0]));
      expect(weeks[2], greaterThan(weeks[1]));
      expect(weeks.sublist(2), everyElement(weeks[2]));

      for (final name in [
        'Calendar',
        'Trackers',
        'Statistics',
        'Progress',
        'Settings',
        'Today',
      ]) {
        final nav = find.widgetWithText(ListTile, name).first;
        await tester.ensureVisible(nav);
        await tester.tap(nav);
        await tester.pumpAndSettle();
        expect(tester.getSize(workspace).width, OdinLayout.workspaceMaxWidth);
        final title = find
            .descendant(of: workspace, matching: find.text(name))
            .first;
        final area = tester.getRect(workspace);
        expect(
          tester.getTopLeft(title).dx,
          name == 'Settings' ? area.center.dx - 380 : area.left,
        );
        if (name == 'Settings') {
          final appearance = find
              .ancestor(
                of: find.text('Appearance'),
                matching: find.byType(DecoratedBox),
              )
              .first;
          expect(tester.getSize(appearance).width, 760);
        }
      }
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
