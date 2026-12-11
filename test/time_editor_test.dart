import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/time_editor.dart';

void main() {
  testWidgets(
    'Digital time supports selection, Backspace, Delete and clipboard',
    (tester) async {
      String clipboard = '59';
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? {'text': clipboard} : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      TimeOfDay? saved;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  saved = (await editOdinTime(
                    context,
                    const TimeOfDay(hour: 0, minute: 0),
                    reset: true,
                  ))?.time;
                },
                child: const Text('Open clock'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      final hour = find.byKey(const ValueKey('time-hour-input'));
      final minute = find.byKey(const ValueKey('time-minute-input'));
      TextEditingController input(Finder field) =>
          tester.widget<TextField>(field).controller!;
      Future<void> paste() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Open clock'));
      expect(input(hour).text, '00');
      expect(input(minute).text, '00');
      await tap(find.widgetWithText(FilledButton, 'Save'));
      expect(saved, const TimeOfDay(hour: 0, minute: 0));

      await tap(find.text('Open clock'));
      await tester.enterText(hour, '23');
      input(hour).selection = const TextSelection.collapsed(offset: 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      expect(input(hour).text, '02');
      input(hour).selection = const TextSelection.collapsed(offset: 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      expect(input(hour).text, '00');
      await tester.enterText(hour, '23');
      await tap(minute);
      input(minute).selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 2,
      );
      await paste();
      expect(input(minute).text, '59');
      input(minute).selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 2,
      );
      clipboard = '060';
      await paste();
      expect(input(minute).text, '59');
      expect(
        find.textContaining('Minutes must be between 00 and 59.'),
        findsOneWidget,
      );
      clipboard = '58';
      await paste();
      expect(input(minute).text, '58');
      expect(
        find.textContaining('Minutes must be between 00 and 59.'),
        findsNothing,
      );
      await tap(find.widgetWithText(FilledButton, 'Save'));
      expect(saved, const TimeOfDay(hour: 23, minute: 58));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
