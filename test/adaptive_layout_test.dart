import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/layout.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/insights/statistics.dart';
import 'package:odin/features/trackers/tracker_repository.dart';
import 'package:odin/features/today/dashboard.dart';

final day = DateTime(2026, 12, 8);

Future<void> showWorkspace(
  WidgetTester tester,
  Size size, {
  bool comfortable = false,
  double dpr = 1,
}) async {
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = size * dpr;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final db = OdinDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await tester.pumpWidget(
    OdinApp(
      today: day,
      environment: Environment.development,
      tasks: TaskRepository(db),
      trackers: TrackerRepository(db),
      preferences: {'comfortable': comfortable ? 1 : 0},
      save: (_, _) async {},
    ),
  );
  await tester.pumpAndSettle();
}

void checkBoard(WidgetTester tester, bool comfortable) {
  final first = day.subtract(Duration(days: day.weekday - 1 + 77));
  final side = comfortable
      ? OdinLayout.comfortableCell
      : OdinLayout.compactCell;
  final rects = [
    for (var i = 0; i < 84; i++)
      tester.getRect(find.byKey(ValueKey(first.add(Duration(days: i))))),
  ];
  for (final rect in rects) {
    expect(rect.width, closeTo(side, .001));
    expect(rect.height, closeTo(side, .001));
  }
  expect(rects.map((r) => r.top).toSet().length, 7);
  expect(rects.map((r) => r.left).toSet().length, 12);
  expect(rects[1].top - rects[0].bottom, closeTo(OdinLayout.boardGap, .001));
  expect(rects[7].left - rects[0].right, closeTo(OdinLayout.boardGap, .001));
}

void main() {
  for (final size in const [
    Size(320, 640),
    Size(360, 800),
    Size(393, 873),
    Size(430, 932),
    Size(768, 1024),
    Size(1024, 768),
    Size(1280, 720),
    Size(1920, 1080),
    Size(2560, 1440),
  ]) {
    for (final comfortable in [false, true]) {
      testWidgets(
        'Six screens at ${size.width} × ${size.height}, comfortable=$comfortable',
        (tester) async {
          await showWorkspace(tester, size, comfortable: comfortable);
          for (final name in destinations) {
            if (name != 'Today') {
              final desktop = size.width >= OdinLayout.sidebarBreakpoint;
              final button = desktop
                  ? find.widgetWithText(ListTile, name)
                  : name == 'Settings'
                  ? find.byTooltip('Settings')
                  : find.byWidgetPredicate(
                      (widget) =>
                          widget is NavigationDestination &&
                          widget.label == name,
                    );
              await tester.tap(button);
              await tester.pumpAndSettle();
            }
            expect(find.text(name), findsWidgets);
            if (name == 'Today') {
              checkBoard(tester, comfortable);
            } else if (name == 'Statistics') {
              expect(find.text('Last 30 days'), findsOneWidget);
              expect(find.byType(ActivityBoard), findsNothing);
            }
            for (final state in tester.stateList<ScrollableState>(
              find.byType(Scrollable),
            )) {
              if (axisDirectionToAxis(state.position.axisDirection) ==
                  Axis.horizontal) {
                expect(
                  find.ancestor(
                    of: find.byWidget(state.widget),
                    matching: find.byWidgetPredicate(
                      (w) => w is ActivityBoard || w is EditableText,
                    ),
                  ),
                  findsOneWidget,
                );
              }
            }
            expect(tester.takeException(), isNull, reason: name);
          }
        },
      );
    }
  }

  for (final dpr in [1.0, 1.25, 1.5]) {
    testWidgets('Live resize preserves Insights period at DPR $dpr', (
      tester,
    ) async {
      await showWorkspace(tester, const Size(1280, 720), dpr: dpr);
      await tester.tap(find.text('Statistics'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Choose period'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<StatsPeriod>, 'Year'),
      );
      await tester.pumpAndSettle();
      for (final width in [1024.0, 761.0, 759.0, 393.0, 760.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 720) * dpr;
        await tester.pumpAndSettle();
        expect(find.text('This year'), findsOneWidget);
        expect(find.byTooltip('Choose period'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('Touch bounds, wheel and nested horizontal date navigation', (
    tester,
  ) async {
    await showWorkspace(tester, const Size(320, 640), comfortable: true);
    final page = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    expect(page.maxScrollExtent, greaterThan(0));
    final touch = await tester.startGesture(const Offset(140, 180));
    await touch.moveBy(const Offset(0, 200));
    await tester.pump();
    expect(page.pixels, 0);
    await touch.up();
    expect(find.byType(StretchingOverscrollIndicator), findsNothing);
    expect(find.byType(GlowingOverscrollIndicator), findsNothing);
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(120, 210),
        scrollDelta: Offset(0, 100),
      ),
    );
    await tester.pumpAndSettle();
    expect(page.pixels, greaterThan(0));
    await tester.flingFrom(const Offset(130, 400), const Offset(0, -350), 3000);
    await tester.pumpAndSettle();
    expect(page.pixels, page.maxScrollExtent);
    final bottom = await tester.startGesture(const Offset(120, 400));
    await bottom.moveBy(const Offset(0, -90));
    await tester.pump();
    expect(page.pixels, page.maxScrollExtent);
    await bottom.up();
    final scroll = find.descendant(
      of: find.byType(ActivityBoard),
      matching: find.byType(Scrollable),
    );
    final horizontal = tester.state<ScrollableState>(scroll).position;
    await tester.ensureVisible(scroll);
    await tester.pumpAndSettle();
    expect(horizontal.maxScrollExtent, greaterThan(0));
    final initial = page.pixels;
    await tester.drag(scroll, const Offset(190, 0));
    await tester.pumpAndSettle();
    expect(horizontal.pixels, greaterThan(0));
    expect(page.pixels, initial);
    final first = day.subtract(Duration(days: day.weekday - 1 + 77));
    await tester.tap(find.byKey(ValueKey(first)));
    await tester.pumpAndSettle();
    expect(find.text('September 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
