import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/adaptive_card_layout.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/insights/analytics_widget.dart';
import 'package:odin/features/insights/charts.dart';
import 'package:odin/features/insights/statistics.dart';
import 'package:odin/features/insights/widget_heatmap.dart';
import 'package:odin/features/reviews/review_repository.dart';
import 'package:odin/features/reviews/review_workspace.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/today/dashboard.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

void main() {
  testWidgets('Board fills real weeks at desktop, half, and narrow widths', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1250, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final today = DateTime(2026, 12, 14);
    final oldDay = DateTime(2026, 12, 4);
    final tasks = TaskRepository(db);
    final trackers = TrackerRepository(db);
    await tasks.add(oldDay, [const TaskDraft('Earlier task')]);
    await tasks.complete((await tasks.read()).on(oldDay).single, true);
    final stats = Statistics(
      await ReviewWorkspace(tasks, trackers, ReviewRepository(db)).read(),
      today,
    );
    final range = (start: today, end: today);
    DateTime? opened;
    var width = PanelWidth.full;
    final boardId = (kind: CardKind.panel, value: 'board');
    const chartId = (kind: CardKind.panel, value: 'bar');
    final board = find.byType(ActivityBoard);
    Future<void> render(double pixels, {bool custom = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(visualDensity: VisualDensity.standard),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: pixels,
                  child: AdaptiveCardLayout([
                    LayoutCard(
                      id: boardId,
                      title: 'Board',
                      family: CardFamily.chart,
                      width: width,
                      child: custom
                          ? WidgetHeatmap(
                              stats,
                              WidgetSource.general(GeneralSource.taskRate),
                              range,
                            )
                          : TaskCompletionBoard(
                              stats,
                              range,
                              (day) => opened = day,
                            ),
                    ),
                    if (!custom && width == PanelWidth.wide && pixels >= 680)
                      const LayoutCard(
                        id: chartId,
                        title: 'Bar',
                        family: CardFamily.chart,
                        width: PanelWidth.wide,
                        child: DataChart(
                          ['First', 'Second'],
                          [
                            (name: 'Completed', values: [1, 2]),
                          ],
                          kind: ChartKind.bar,
                        ),
                      ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await render(1200);
    final full = tester.widget<ActivityBoard>(board);
    expect(full.title, taskCompletionBoardTitle);
    expect(full.visibleWeeks, 40);
    expect(full.selectedDates, isNull);
    expect(full.end, DateTime(2026, 12, 20));
    expect(full.detailFor!(oldDay).status, '100%');
    expect(full.detailFor!(DateTime(2026, 12, 5)).status, 'No plan');
    expect(full.detailFor!(DateTime(2026, 11, 1)).status, 'No data');
    expect(full.detailFor!(DateTime(2026, 12, 15)).status, 'Future');
    await tester.tap(
      find
          .ancestor(
            of: find.byKey(ValueKey(oldDay)),
            matching: find.byType(InkWell),
          )
          .first,
    );
    expect(opened, oldDay);
    expect(tester.getSize(find.byKey(ValueKey(oldDay))), const Size.square(24));

    width = PanelWidth.wide;
    await render(1200);
    expect(tester.widget<ActivityBoard>(board).visibleWeeks, 18);
    final boardRect = tester.getRect(find.byKey(ValueKey(boardId)));
    final chartRect = tester.getRect(find.byKey(ValueKey(chartId)));
    expect(boardRect.top, chartRect.top);
    expect(boardRect.height, chartRect.height);
    await render(328);
    expect(tester.widget<ActivityBoard>(board).visibleWeeks, 9);
    await render(328, custom: true);
    expect(tester.widget<ActivityBoard>(board).visibleWeeks, 1);
    expect(tester.widget<ActivityBoard>(board).selectedDates, range);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
