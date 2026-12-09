import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/layout.dart';
import 'package:odin/app/panel_preview.dart';

void main() {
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



