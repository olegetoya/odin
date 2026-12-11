import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/time_editor.dart';

void main() {
  testWidgets('Digital time retains logical digits across focus changes', (
    tester,
  ) async {
    final results = <({TimeOfDay? time})?>[];
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => results.add(
                await editOdinTime(
                  context,
                  const TimeOfDay(hour: 23, minute: 25),
                  reset: true,
                ),
              ),
              child: const Text('Open clock'),
            ),
          ),
        ),
      ),
    );
    final hour = find.byKey(const ValueKey('time-hour-input'));
    final minute = find.byKey(const ValueKey('time-minute-input'));
    TextEditingController input(Finder field) =>
        tester.widget<TextField>(field).controller!;
    Future<void> focus(Finder field) async {
      await tester.tap(field);
      await tester.pump();
      input(field).selection = const TextSelection.collapsed(offset: 2);
    }

    Future<void> raw(String text) async {
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
      );
      await tester.pump();
    }

    await tester.tap(find.text('Open clock'));
    await tester.pumpAndSettle();
    await focus(hour);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(input(hour).text, '00');
    await focus(minute);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(input(minute).text, '02');
    await focus(hour);
    await raw('003');
    expect(input(hour).text, '03');
    await raw('030');
    expect(input(hour).text, '03');
    await focus(minute);
    await raw('025');
    expect(input(minute).text, '25');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(results.single?.time, const TimeOfDay(hour: 3, minute: 25));

    await tester.tap(find.text('Open clock'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(results, hasLength(1));
    expect(find.text('Time unset'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(results.last, (time: null));

    await tester.tap(find.text('Open clock'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    await focus(hour);
    await raw('001');
    expect(input(hour).text, '01');
    await raw('012');
    expect(input(hour).text, '12');
    await raw('123');
    expect(input(hour).text, '12');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(results.last?.time, const TimeOfDay(hour: 12, minute: 0));

    await tester.tap(find.text('Open clock'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(results.last, isNull);
  });
}
