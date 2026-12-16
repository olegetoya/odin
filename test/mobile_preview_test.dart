import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/features/insights/analytics_widget_editor.dart';

void main() {
  for (final width in [343.0, 360.0, 393.0, 411.0]) {
    testWidgets(
      'Mobile preview sizes to the card and preserves its expanded state at $width px',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 800);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        addTearDown(tester.view.resetViewInsets);
        bool tall = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => StatefulBuilder(
                      builder: (_, update) => AnalyticsDialog(
                        title: 'Preview test',
                        width: width,
                        fullscreen: true,
                        content: Column(
                          children: [
                            const TextField(
                              decoration: InputDecoration(labelText: 'Title'),
                            ),
                            TextButton(
                              onPressed: () => update(() => tall = !tall),
                              child: const Text('Display as'),
                            ),
                            const SizedBox(
                              height: 800,
                              child: Text('Later settings'),
                            ),
                          ],
                        ),
                        mobilePreview: SizedBox(
                          height: tall ? 360 : 80,
                          child: const Text('Preview card'),
                        ),
                        actions: [
                          FilledButton(
                            onPressed: () {},
                            child: const Text('Create'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  child: const Text('Open editor'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open editor'));
        await tester.pumpAndSettle();
        final preview = find.byKey(const ValueKey('editor-preview-viewport'));
        final display = find.text('Display as');
        expect(preview, findsNothing);
        await tester.tap(find.text('Live preview'));
        await tester.pumpAndSettle();
        expect(tester.getSize(preview).height, 80);
        await tester.tap(display);
        await tester.pumpAndSettle();
        expect(tester.getSize(preview).height, 360);
        expect(find.text('Create').hitTestable(), findsOneWidget);
        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await tester.pumpAndSettle();
        expect(preview, findsNothing);
        expect(find.text('Live preview').hitTestable(), findsOneWidget);
        expect(find.text('Create').hitTestable(), findsOneWidget);
        expect(
          tester.getBottomLeft(find.byType(FilledButton)).dy,
          lessThan(480),
        );
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(tester.getSize(preview).height, 360);
        await tester.drag(preview, const Offset(0, 90));
        await tester.pumpAndSettle();
        expect(preview, findsNothing);
        await tester.tap(find.text('Live preview'));
        await tester.pumpAndSettle();
        await tester.drag(find.text('Live preview'), const Offset(0, 90));
        await tester.pumpAndSettle();
        expect(preview, findsNothing);
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }
}
