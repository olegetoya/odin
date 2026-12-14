import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/adaptive_card_layout.dart';
import 'package:odin/app/obsidian.dart';

LayoutCardId panel(String name) => (kind: CardKind.panel, value: name);

LayoutCard card(String name, CardFamily family, PanelWidth width) => LayoutCard(
  id: panel(name),
  title: name,
  family: family,
  width: width,
  child: Panel(name, const Text('Value')),
);

void main() {
  test('Packing preserves order, families, holes and stored preferences', () {
    const wide = LayoutPolicy(1200, true, 1);
    const narrow = LayoutPolicy(360, false, 1);
    const largeText = LayoutPolicy(360, false, 1.5);
    final quarter = card('Quarter', CardFamily.metric, PanelWidth.single);
    final half = card('Half', CardFamily.metric, PanelWidth.wide);
    final chart = card('Chart', CardFamily.chart, PanelWidth.wide);
    final rows = wide.rows([quarter, chart, half, quarter]);
    expect(rows.map((row) => row.map((slot) => slot.card.title).toList()), [
      ['Quarter'],
      ['Chart'],
      ['Half', 'Quarter'],
    ]);
    expect(rows.first.single.width, 289.5);
    expect(rows[1].single.width, 593);
    expect(narrow.effective(quarter, quarter.width), 173);
    expect(largeText.effective(quarter, quarter.width), 360);
    expect(largeText.choices(quarter), hasLength(1));
    expect(quarter.width, PanelWidth.single);
    expect(
      wide.rows([chart, card('Full', CardFamily.chart, PanelWidth.full)]),
      hasLength(2),
    );
  });

  testWidgets('One long press picks up the card and previews baseline swaps', (
    tester,
  ) async {
    var cards = [
      for (final name in ['One', 'Two', 'Three'])
        card(name, CardFamily.solo, PanelWidth.full),
    ];
    var editing = false;
    var commits = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => SingleChildScrollView(
              child: AdaptiveCardLayout(
                cards,
                editing: editing,
                enter: () => setState(() => editing = true),
                reorder: (ids) => setState(() {
                  commits++;
                  cards = [
                    for (final id in ids)
                      cards.firstWhere((item) => item.id == id),
                  ];
                }),
              ),
            ),
          ),
        ),
      ),
    );
    Finder slot(String title) => find.byKey(ValueKey(panel(title)));
    final first = tester.getRect(slot('One'));
    final second = tester.getRect(slot('Two'));
    final third = tester.getRect(slot('Three'));
    final gesture = await tester.startGesture(
      first.center,
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    expect(editing, isTrue);
    await gesture.moveTo(second.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.getTopLeft(slot('Two')).dy, lessThan(second.top));
    await gesture.moveTo(third.center);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(slot('Two')).dy, closeTo(second.top, 1));
    expect(tester.getTopLeft(slot('Three')).dy, first.top);
    expect(commits, 0);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(cards.map((item) => item.title), ['Three', 'Two', 'One']);
    expect(commits, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Resize reflows during the gesture and cancellation restores width',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var commits = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdaptiveCardLayout(
                [
                  card('Metric', CardFamily.metric, PanelWidth.single),
                  card('Next', CardFamily.metric, PanelWidth.single),
                ],
                editing: true,
                resize: (_, _) => commits++,
              ),
            ),
          ),
        ),
      );
      final metric = find.byKey(ValueKey(panel('Metric')));
      final width = tester.getSize(metric).width;
      final corner = find.byTooltip('Drag horizontally to resize Metric');
      final start = tester.getCenter(corner);
      final drag = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(20, 0));
      await drag.moveBy(const Offset(420, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 130));
      expect(tester.getSize(metric).width, greaterThan(width));
      expect(commits, 0);
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(tester.getSize(metric).width, width);
      expect(commits, 0);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
