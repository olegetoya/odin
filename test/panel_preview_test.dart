import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/layout.dart';
import 'package:odin/app/panel_preview.dart';
import 'package:odin/app/sticky_disclosure.dart';

void main() {
  testWidgets('Expanded footer is local and returns to its natural position', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final viewport = find.byKey(const ValueKey('test viewport'));
    var expanded = true;
    var presses = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 300,
              child: SingleChildScrollView(
                key: const ValueKey('test viewport'),
                controller: scroll,
                child: StatefulBuilder(
                  builder: (context, update) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 180),
                      if (expanded)
                        StickyDisclosure(
                          collapse: () => update(() => expanded = false),
                          body: Column(
                            children: [
                              for (var index = 0; index < 20; index++)
                                SizedBox(
                                  height: 45,
                                  width: double.infinity,
                                  child: TextButton(
                                    onPressed: () => presses++,
                                    child: Text('Row $index'),
                                  ),
                                ),
                            ],
                          ),
                          footer: (collapse) => TextButton(
                            onPressed: collapse,
                            child: const Text('Show less'),
                          ),
                        )
                      else
                        const SizedBox(
                          height: 60,
                          child: Text('Collapsed panel'),
                        ),
                      const SizedBox(height: 600),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final footer = find.widgetWithText(TextButton, 'Show less');
    scroll.jumpTo(310);
    await tester.pump();
    expect(footer, findsOneWidget);
    expect(tester.getBottomLeft(footer).dy, tester.getBottomLeft(viewport).dy);
    await tester.tapAt(const Offset(20, 230));
    expect(presses, 1);
    scroll.jumpTo(980);
    await tester.pump();
    expect(
      tester.getBottomLeft(footer).dy,
      lessThan(tester.getBottomLeft(viewport).dy),
    );
    scroll.jumpTo(1140);
    await tester.pump();
    expect(footer.hitTestable(), findsNothing);
    scroll.jumpTo(760);
    await tester.pump();
    await tester.tap(footer);
    await tester.pumpAndSettle();
    expect(find.text('Collapsed panel').hitTestable(), findsOneWidget);
    expect(scroll.offset, 180);
  });

  testWidgets(
    'Either column fills through whole date groups at a fixed height',
    (tester) async {
      for (final reverse in [false, true]) {
        var expanded = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: 600,
                child: StatefulBuilder(
                  builder: (context, update) {
                    PanelPreview panel(String label, List<double> heights) =>
                        PanelPreview(
                          label: label,
                          header: const SizedBox(height: 48),
                          empty: const SizedBox.shrink(),
                          toggle: () => update(() => expanded = !expanded),
                          expanded: label == 'short' && expanded,
                          rows: [
                            for (final (index, height) in heights.indexed)
                              SizedBox(
                                height: height,
                                child: Text('$label $index'),
                              ),
                          ],
                        );
                    final short = panel('short', [
                      20,
                      20,
                      20,
                      20,
                      20,
                      24,
                      10,
                      100,
                    ]);
                    final tall = panel('tall', [38, 38, 38, 38, 38]);
                    return UnconstrainedBox(
                      constrainedAxis: Axis.horizontal,
                      alignment: Alignment.topCenter,
                      child: EqualHeightPanels(
                        first: reverse ? tall : short,
                        second: reverse ? short : tall,
                        secondWidth: 293,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final pair = find.byType(EqualHeightPanels);
        final height = tester.getSize(pair).height;
        expect(height, 238);
        expect(find.text('short 6'), findsOneWidget);
        expect(find.text('short 7'), findsNothing);
        await tester.tap(find.text('1 more'));
        await tester.pumpAndSettle();
        expect(find.text('short 7'), findsOneWidget);
        expect(tester.getSize(pair).height, greaterThan(height));
        await tester.tap(find.text('Show less'));
        await tester.pumpAndSettle();
        expect(tester.getSize(pair).height, height);
        expect(tester.takeException(), isNull);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
