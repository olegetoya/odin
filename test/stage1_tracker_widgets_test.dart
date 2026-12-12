import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/core/day.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_editor.dart';
import 'package:odin/features/trackers/tracker_repository.dart';
import 'package:odin/features/trackers/tracker_row.dart';
import 'package:odin/features/trackers/tracker_time_dialog.dart';

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Windows mask replaces four digits, skips the colon and retains the last valid draft',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      String clipboard = '2401';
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
      final results = <({int? minutes})?>[];
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  for (final (duration, title) in [
                    (true, 'Duration'),
                    (false, 'Time'),
                  ])
                    TextButton(
                      onPressed: () async => results.add(
                        await editTrackerTime(
                          context,
                          14 * 60 + 25,
                          duration: duration,
                        ),
                      ),
                      child: Text(title),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      final field = find.byKey(const ValueKey('tracker-hour-minute-input'));
      TextEditingController input() =>
          tester.widget<TextField>(field).controller!;
      Future<void> digit(String digit) async {
        final old = input().value;
        final selection = old.selection;
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: old.text.replaceRange(selection.start, selection.end, digit),
            selection: TextSelection.collapsed(
              offset: selection.start + digit.length,
            ),
          ),
        );
        await tester.pump();
      }

      await tap(tester, find.text('Duration'));
      expect(input().text, '14:25');
      expect(input().selection.baseOffset, 0);
      await digit('2');
      expect(input().text, '2–:––');
      await digit('3');
      expect(input().selection.baseOffset, 3);
      await digit('5');
      await digit('9');
      expect(input().text, '23:59');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(input().text, '23:59');
      expect(find.textContaining('Save keeps 23:59.'), findsOneWidget);
      clipboard = '24:00';
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(input().text, '24:00');
      await tap(tester, find.text('Save'));
      expect(results.last, (minutes: 1440));

      await tap(tester, find.text('Time'));
      await tester.enterText(field, '0935');
      expect(input().text, '09:35');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(input().text, '09:3–');
      await digit('7');
      expect(input().text, '09:37');
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(input().text, '09:3–');
      await tap(tester, find.text('Save'));
      expect(results.last, (minutes: 577));

      await tap(tester, find.text('Time'));
      await tester.enterText(field, '24:00');
      expect(input().text, '14:25');
      await tap(tester, find.text('Reset'));
      expect(input().text, '––:––');
      await tap(tester, find.text('Save'));
      expect(results.last, (minutes: null));
      await tap(tester, find.text('Time'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(results.last, isNull);
    },
  );

  testWidgets(
    'Android Duration wheels snap and set minutes to zero when hours reach 24',
    (tester) async {
      final results = <({int? minutes})?>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => results.add(
                  await editTrackerTime(context, 1439, duration: true),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      final hours = find.byKey(const ValueKey('Hours'));
      final minutes = find.byKey(const ValueKey('Minutes'));
      FixedExtentScrollController controller(Finder wheel) =>
          tester.widget<ListWheelScrollView>(wheel).controller!
              as FixedExtentScrollController;
      await tap(tester, find.text('Open'));
      expect(controller(hours).selectedItem, 23);
      expect(controller(minutes).selectedItem, 59);
      expect(find.byType(TextField), findsNothing);
      await tester.drag(minutes, const Offset(0, -46));
      await tester.pumpAndSettle();
      expect(controller(minutes).selectedItem % 60, 0);
      expect(controller(hours).selectedItem, 23);
      controller(minutes).jumpToItem(59);
      await tester.pumpAndSettle();
      await tester.drag(hours, const Offset(0, -46));
      await tester.pumpAndSettle();
      expect(controller(hours).selectedItem, 24);
      expect(minutes, findsNothing);
      await tap(tester, find.text('Save'));
      expect(results.last, (minutes: 1440));
      await tap(tester, find.text('Open'));
      controller(hours).jumpToItem(24);
      await tester.pumpAndSettle();
      await tester.drag(hours, const Offset(0, 46));
      await tester.pumpAndSettle();
      expect(controller(hours).selectedItem, 23);
      expect(controller(minutes).selectedItem, 0);
      await tap(tester, find.text('Save'));
      expect(results.last, (minutes: 1380));
    },
  );

  testWidgets(
    'Limit warning compares the active threshold and cancel or back preserves the editor draft',
    (tester) async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final today = DateTime(2026, 12, 12);
      final repo = TrackerRepository(db, clock: () => today);
      final start = localDay(today, -10);
      await repo.create(
        TrackerDraft(
          title: 'Coffee',
          kind: TrackerKind.limit,
          unit: TrackerUnit.count,
          icon: TrackerIcon.coffee,
          start: start,
          limit: 3,
        ),
      );
      final tracker = (await repo.read()).trackers.single;
      await db.customStatement(
        'INSERT INTO tracker_goal_versions VALUES (?, ?, ?, 1, 0, 0, 8, ?, 0)',
        ['pending', tracker.id, dayKey(localDay(today, 2)), 'legacy'],
      );
      var snapshot = await repo.read();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    editTracker(context, snapshot, today, tracker, repo),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      final limit = find.byKey(const ValueKey('daily limit'));
      final save = find.text('Save');
      await tap(tester, find.text('Open'));
      expect(find.text('3'), findsOneWidget);
      await tester.enterText(limit, '5');
      await tap(tester, save);
      expect(find.text('Increase daily limit?'), findsOneWidget);
      expect(find.text('Applies starting today.'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Increase daily limit?'), findsNothing);
      expect(find.text('5'), findsOneWidget);
      expect((await repo.read()).goal(tracker, today)?.limit, 3);
      await tap(tester, save);
      await tap(tester, find.text('Cancel').hitTestable());
      expect(find.text('5'), findsOneWidget);
      await tap(tester, save);
      await tap(tester, find.text('Increase limit'));
      final saved = await repo.read();
      expect(saved.goal(tracker, localDay(today, -1))?.limit, 3);
      expect(saved.goal(tracker, today)?.limit, 5);
      expect(saved.goal(tracker, localDay(today, 2))?.limit, 5);
      expect(find.text('Edit tracker'), findsNothing);

      snapshot = await repo.read();
      await tap(tester, find.text('Open'));
      expect(find.text('5'), findsOneWidget);
      await tester.enterText(limit, '3');
      await tap(tester, save);
      expect(find.text('Increase daily limit?'), findsNothing);
      expect((await repo.read()).goal(tracker, today)?.limit, 3);
    },
  );

  testWidgets(
    'Time and Duration keep aligned holders and a fixed layout through Start, Stop and Undo',
    (tester) async {
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final day = DateTime(2026, 12, 12);
      var now = day;
      final repo = TrackerRepository(db, clock: () => now);
      for (final kind in [TrackerKind.time, TrackerKind.duration]) {
        await repo.create(
          TrackerDraft(
            title: 'Very long ${kind.label} title at 130% text scale',
            kind: kind,
            unit: kind.units.first,
            icon: TrackerIcon.check,
            start: day,
          ),
        );
      }
      final trackers = repo.watch();
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Scaffold(
            body: StreamBuilder(
              stream: trackers,
              initialData: await repo.read(),
              builder: (context, snapshot) => SizedBox(
                width: 311,
                child: Column(
                  children: [
                    for (final tracker in snapshot.requireData.trackers)
                      TrackerRow(
                        tracker: tracker,
                        day: day,
                        today: day,
                        data: snapshot.requireData,
                        repository: repo,
                        onTrackersPage: true,
                        actions: [(label: 'History', run: () {})],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final holders = find.byKey(const ValueKey('tracker-time-holder'));
      final idle = tester.getRect(holders.last);
      final row = tester.getSize(find.byType(TrackerRow).last);
      expect(tester.getRect(holders.first).right, idle.right);
      expect(tester.getSize(holders.first), idle.size);
      await tap(tester, find.byTooltip('Start stopwatch'));
      now = now.add(const Duration(seconds: 65));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('00:01:05'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(holders.last).onPressed, isNull);
      expect(tester.getRect(holders.last), idle);
      expect(tester.getSize(find.byType(TrackerRow).last), row);
      await tap(tester, find.byTooltip('Stop stopwatch'));
      expect((await repo.read()).durationSessions, isEmpty);
      expect(tester.getRect(holders.last), idle);
      await tap(tester, find.text('Undo'));
      expect(find.text('Set duration'), findsOneWidget);
      expect((await repo.read()).durationCarry, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Each tracker editor saves and reopens every editable field', (
    tester,
  ) async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final today = DateTime(2026, 12, 12);
    final start = localDay(today, -10);
    final repo = TrackerRepository(db, clock: () => today);
    for (final kind in TrackerKind.values) {
      await repo.create(
        TrackerDraft(
          title: kind.label,
          kind: kind,
          unit: kind.units.first,
          icon: TrackerIcon.check,
          start: start,
          limit: kind == TrackerKind.limit ? 3 : null,
        ),
      );
      final before = (await repo.read()).trackers.last;
      final context = Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            final snapshot = await repo.read();
            if (!context.mounted) return;
            final tracker = snapshot.trackers.singleWhere(
              (t) => t.id == before.id,
            );
            await editTracker(context, snapshot, today, tracker, repo);
          },
          child: const Text('Open editor'),
        ),
      );
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: context)));
      final open = find.text('Open editor');
      final name = find.byType(TextFormField).first;
      final completion = find.byKey(const ValueKey('completion XP'));
      final weeklyXp = find.byKey(const ValueKey('weekly XP'));
      final limit = find.byKey(const ValueKey('daily limit'));
      final target = find.byType(DropdownButtonFormField<int>);
      final save = find.text('Save');
      await tap(tester, open);
      if (kind == TrackerKind.numeric) {
        await tester.enterText(name, '');
        await tap(tester, save);
        expect(find.text('Enter a tracker name'), findsOneWidget);
      }
      final nextName = 'Updated ${kind.label}';
      await tester.enterText(name, nextName);
      await tap(tester, find.textContaining('Icon ·'));
      await tap(tester, find.bySemanticsLabel(TrackerIcon.book.label));
      await tap(tester, find.text('Select icon'));
      if (kind.habit) await tester.enterText(completion, '17');
      if (kind == TrackerKind.weekly) {
        await tap(tester, target);
        await tap(tester, find.text('4').hitTestable());
        await tester.enterText(weeklyXp, '34');
      }
      if (kind == TrackerKind.limit) await tester.enterText(limit, '2');
      await tap(tester, save);
      expect(find.text('Increase daily limit?'), findsNothing);
      expect(find.text('Edit tracker'), findsNothing);
      final snapshot = await TrackerRepository(db, clock: () => today).read();
      final updated = snapshot.trackers.singleWhere((t) => t.id == before.id);
      expect(
        (updated.title, updated.icon, updated.unit, updated.start),
        (nextName, TrackerIcon.book, before.unit, start),
      );
      await tap(tester, open);
      expect(find.text(nextName), findsOneWidget);
      expect(find.textContaining(TrackerIcon.book.label), findsOneWidget);
      if (kind.habit) expect(find.text('17'), findsOneWidget);
      if (kind == TrackerKind.weekly) {
        expect(find.text('4'), findsOneWidget);
        expect(find.text('34'), findsOneWidget);
      }
      if (kind == TrackerKind.limit) expect(find.text('2'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
    }
  });
}
