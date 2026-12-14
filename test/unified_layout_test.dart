import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/adaptive_card_layout.dart';
import 'package:odin/app/obsidian.dart';
import 'package:odin/app/layout_card_actions.dart';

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

  testWidgets('A held card can move onto a card revealed by Customize', (
    tester,
  ) async {
    final cards = [
      for (final name in ['One', 'Two', 'Revealed'])
        card(name, CardFamily.solo, PanelWidth.full),
    ];
    var editing = false;
    List<LayoutCardId>? order;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => SingleChildScrollView(
              child: AdaptiveCardLayout(
                editing ? cards : cards.take(2).toList(),
                editing: editing,
                enter: () => setState(() => editing = true),
                reorder: (ids) => order = ids,
              ),
            ),
          ),
        ),
      ),
    );
    final first = find.byKey(ValueKey(panel('One')));
    final touch = await tester.startGesture(tester.getCenter(first));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await tester.pumpAndSettle();
    await touch.moveTo(
      tester.getCenter(find.byKey(ValueKey(panel('Revealed')))),
    );
    await tester.pumpAndSettle();
    await touch.up();
    await tester.pumpAndSettle();
    expect(order, [panel('Revealed'), panel('Two'), panel('One')]);
    expect(tester.takeException(), isNull);
  });

  for (final (label, edge, delta) in [
    ('First', true, 36.0),
    ('Second', false, -36.0),
  ]) {
    testWidgets(
      'Windows resizes $label chart from its interior side and reverses',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var commits = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AdaptiveCardLayout(
                  [
                    card('First', CardFamily.chart, PanelWidth.wide),
                    card('Second', CardFamily.chart, PanelWidth.wide),
                  ],
                  editing: true,
                  resize: (_, _) => commits++,
                ),
              ),
            ),
          ),
        );
        Finder slot(String name) => find.byKey(ValueKey(panel(name)));
        final other = slot(label == 'First' ? 'Second' : 'First');
        final tile = slot(label);
        final original = tester.getRect(tile);
        final handle = find.byKey(ValueKey((panel(label), edge)));
        final point = tester.getCenter(handle);
        final drag = await tester.startGesture(
          point,
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveTo(point.translate(delta, 0));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 125));
        expect(tester.getSize(tile).width, greaterThan(593));
        expect(commits, 0);
        await tester.pumpAndSettle();
        expect(tester.getSize(tile).width, 1200);
        expect(tester.getTopLeft(tile).dy, isNot(tester.getTopLeft(other).dy));
        await drag.moveTo(point);
        await tester.pumpAndSettle();
        expect(tester.getRect(tile), original);
        await drag.moveTo(point.translate(delta * 2, 0));
        await tester.pumpAndSettle();
        expect(tester.getSize(tile).width, 1200);
        await drag.cancel();
        await tester.pumpAndSettle();
        expect(tester.getRect(tile), original);
        expect(commits, 0);
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  }

  for (final (label, edge, startWidth, targetWidth, targetTop) in [
    ('First', true, PanelWidth.wide, 1200.0, false),
    ('Second', false, PanelWidth.wide, 1200.0, true),
    ('First', false, PanelWidth.full, 593.0, false),
    ('First', true, PanelWidth.full, 593.0, false),
  ]) {
    testWidgets(
      'Resize hover paints one destination for $label from ${edge ? 'right' : 'left'} at ${startWidth.name}',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AdaptiveCardLayout(
                  [
                    card('First', CardFamily.chart, startWidth),
                    card('Second', CardFamily.chart, PanelWidth.wide),
                  ],
                  editing: true,
                  resize: (_, _) {},
                ),
              ),
            ),
          ),
        );
        final tile = find.byKey(ValueKey(panel(label)));
        final original = tester.getRect(tile);
        final grid = tester.renderObject(tile).parent!;
        final handle = find.byKey(ValueKey((panel(label), edge)));
        final cursor = TestPointer(40, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          cursor.addPointer(location: tester.getCenter(handle)),
        );
        await tester.sendEventToBinding(cursor.hover(tester.getCenter(handle)));
        await tester.pumpAndSettle();
        final top = targetTop ? original.height + 14 : 0.0;
        final shape = RRect.fromRectAndRadius(
          Rect.fromLTWH(0, top, targetWidth, original.height).deflate(1),
          const Radius.circular(4),
        );
        final outline = (Path()..addRRect(shape)).computeMetrics().single;
        expect(
          grid,
          paints..something(
            (method, arguments) =>
                method == #drawRRect && arguments.first == shape,
          ),
        );
        expect(
          grid,
          paintsExactlyCountTimes(#drawPath, (outline.length / 8).ceil()),
        );
        expect(grid, paintsExactlyCountTimes(#drawParagraph, 5));
        expect(tester.getRect(tile), original);
        await tester.sendEventToBinding(cursor.hover(const Offset(10, 800)));
        await tester.pumpAndSettle();
        expect(grid, paintsExactlyCountTimes(#drawPath, 0));
        await tester.sendEventToBinding(cursor.removePointer());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  }

  testWidgets('Mouse hover and wheel scroll without picking up a card', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    var commits = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 240,
            child: SingleChildScrollView(
              controller: scroll,
              child: AdaptiveCardLayout(
                [
                  for (var index = 0; index < 8; index++)
                    card('Card $index', CardFamily.solo, PanelWidth.full),
                ],
                editing: true,
                reorder: (_) => commits++,
              ),
            ),
          ),
        ),
      ),
    );
    final target = tester.getCenter(find.byKey(ValueKey(panel('Card 0'))));
    final cursor = TestPointer(41, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(cursor.addPointer(location: target));
    await tester.sendEventToBinding(cursor.hover(target));
    await tester.sendEventToBinding(cursor.hover(target.translate(18, 18)));
    await tester.sendEventToBinding(
      PointerScrollEvent(
        kind: PointerDeviceKind.mouse,
        position: target,
        scrollDelta: const Offset(0, 145),
      ),
    );
    await tester.pumpAndSettle();
    expect(scroll.offset, 145);
    expect(
      tester
          .widgetList<OverlayPortal>(find.byType(OverlayPortal))
          .any((portal) => portal.controller.isShowing),
      isFalse,
    );
    expect(commits, 0);
    await tester.sendEventToBinding(cursor.removePointer());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Editor body suppresses controls and rejects another grid', (
    tester,
  ) async {
    var commits = 0;
    var toggles = 0;
    var removals = 0;
    final goals = [
      LayoutCard(
        id: panel('First'),
        title: 'First',
        child: Panel(
          'First',
          TextButton(
            onPressed: () => toggles++,
            child: const Text('Change value'),
          ),
        ),
        action: layoutRemove('Remove from page', () => removals++),
      ),
      card('Second', CardFamily.solo, PanelWidth.full),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                AdaptiveCardLayout(
                  goals,
                  editing: true,
                  reorder: (_) => commits++,
                ),
                const SizedBox(height: 32),
                AdaptiveCardLayout(
                  [card('Statistic', CardFamily.solo, PanelWidth.full)],
                  editing: true,
                  reorder: (_) => commits++,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final first = find.byKey(ValueKey(panel('First')));
    final second = find.byKey(ValueKey(panel('Second')));
    final baseline = tester.getRect(second);
    await tester.tapAt(tester.getCenter(find.text('Change value')));
    expect(toggles, 0);
    expect(commits, 0);
    await tester.tap(find.byTooltip('Remove from page'));
    expect(removals, 1);
    final drag = await tester.startGesture(
      tester.getCenter(first),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveTo(baseline.center);
    await tester.pumpAndSettle();
    expect(tester.getRect(second).top, lessThan(baseline.top));
    await drag.moveTo(
      tester.getCenter(find.byKey(ValueKey(panel('Statistic')))),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(second), baseline);
    expect(
      tester
          .widgetList<OverlayPortal>(find.byType(OverlayPortal))
          .any((portal) => portal.controller.isShowing),
      isTrue,
    );
    await drag.up();
    await tester.pumpAndSettle();
    expect(commits, 0);
    expect(
      tester
          .widgetList<OverlayPortal>(find.byType(OverlayPortal))
          .any((portal) => portal.controller.isShowing),
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Android touch grows a metric and has no edge handles for charts',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      PanelWidth? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdaptiveCardLayout(
                [
                  card('Metric', CardFamily.metric, PanelWidth.single),
                  card('Chart', CardFamily.chart, PanelWidth.full),
                ],
                editing: true,
                resize: (_, width) => result = width,
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(ValueKey((panel('Chart'), true))), findsNothing);
      final p = tester.getCenter(find.byKey(ValueKey((panel('Metric'), true))));
      final gesture = await tester.startGesture(p);
      await gesture.moveTo(p.translate(38, 0));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(ValueKey(panel('Metric')))).width, 360);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(result, PanelWidth.full);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
