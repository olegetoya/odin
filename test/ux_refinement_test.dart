import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/date_time.dart';
import 'package:odin/app/day_picker.dart';
import 'package:odin/app/obsidian.dart';
import 'package:odin/app/undo.dart';
import 'package:odin/app/shell.dart';
import 'package:odin/core/day.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_repository.dart';
import 'package:odin/features/trackers/tracker_row.dart';

class _VersionFour extends OdinDatabase {
  _VersionFour(super.executor);

  @override
  int get schemaVersion => 4;
}

void main() {
  test('All English date formats round-trip and reject invalid days', () {
    final day = DateTime(2026, 12, 31);
    const examples = [
      '31.12.2026',
      '31/12/2026',
      '12/31/2026',
      '2026-12-31',
      '31 Dec 2026',
    ];
    for (final (index, format) in OdinDateFormat.values.indexed) {
      final localization = OdinDateLocalizations(format);
      expect(localization.formatFullDate(day), examples[index]);
      expect(localization.parseCompactDate(examples[index]), day);
      expect(
        localization.parseCompactDate(
          format.formatter
              .format(DateTime(2026, 4, 30))
              .replaceFirst('30', '31'),
        ),
        isNull,
      );
    }
  });

  testWidgets(
    'Date picker opens as a calendar and accepts typing and shortcuts',
    (tester) async {
      final today = DateTime(2026, 12, 7);
      DateTime? picked;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [OdinDateDelegate(OdinDateFormat.iso)],
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  picked = await pickDay(
                    context,
                    localDay(today, 1),
                    'Move tasks to',
                    exclude: today,
                    shortcutsFrom: today,
                  );
                },
                child: const Text('Move'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await tap('Move');
      expect(find.byType(CalendarDatePicker), findsOneWidget);
      await tap('Tomorrow');
      expect(picked, DateTime(2026, 12, 8));
      await tap('Move');
      await tap('Next Monday');
      expect(picked, DateTime(2026, 12, 14));
      await tap('Move');
      await tap('Enter date');
      await tester.enterText(
        find.byKey(const ValueKey('manual-date-input')),
        '2027-01-03',
      );
      await tap('OK');
      expect(picked, DateTime(2027, 1, 3));
    },
  );

  testWidgets(
    'Date and time preferences update the preview and survive app restart',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final today = DateTime(2026, 12, 8);
      final tasks = TaskRepository(db);
      final trackers = TrackerRepository(db);
      await tasks.add(today, [
        const TaskDraft('Read', startMinute: 17 * 60 + 5),
      ]);
      Future<void> start() async {
        await tester.pumpWidget(
          OdinApp(
            environment: Environment.production,
            today: today,
            tasks: tasks,
            trackers: trackers,
            preferences: await db.preferences(),
            save: db.save,
          ),
        );
        await tester.pumpAndSettle();
      }

      await start();
      expect(find.text('08.12.2026'), findsOneWidget);
      expect(find.text('17:05'), findsOneWidget);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      Future<void> choose(String visible, String option) async {
        await tester.ensureVisible(find.text(visible));
        await tester.pumpAndSettle();
        await tester.tap(find.text(visible));
        await tester.pumpAndSettle();
        await tester.tap(find.text(option).last);
        await tester.pumpAndSettle();
      }

      await choose('DD.MM.YYYY', 'YYYY-MM-DD');
      await choose('24-hour', '12-hour');
      expect(find.text('2026-12-31 · 5:05 PM'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await start();
      expect(find.text('2026-12-08'), findsOneWidget);
      expect(find.text('5:05 PM'), findsOneWidget);
    },
  );

  testWidgets(
    'Undo expires under accessible navigation and immediately replaces old offers',
    (tester) async {
      late ScaffoldMessengerState messenger;
      final undone = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(accessibleNavigation: true),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                messenger = ScaffoldMessenger.of(context);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      Future<void> change(String id, {bool offerUndo = true}) async {
        await saveChange(
          messenger,
          () async => id,
          undo: offerUndo
              ? (
                  message: id,
                  restore: (id) async {
                    undone.add(id);
                    return true;
                  },
                )
              : null,
        );
        await tester.pumpAndSettle();
      }

      await change('Quiet', offerUndo: false);
      expect(find.byType(SnackBar), findsNothing);
      await change('First');
      final staleAction = tester
          .widget<SnackBarAction>(find.byType(SnackBarAction))
          .onPressed;
      await change('Second');
      expect(find.text('First'), findsNothing);
      staleAction();
      expect(undone, isEmpty);
      await change('Independent', offerUndo: false);
      expect(find.text('Second'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(undone, ['Second']);
      await change('Third');
      final expiredAction = tester
          .widget<SnackBarAction>(find.byType(SnackBarAction))
          .onPressed;
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Undo'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Undo'), findsNothing);
      expiredAction();
      expect(undone, ['Second']);
      await saveChange(messenger, () async => throw StateError('failed'));
      await tester.pumpAndSettle();
      expect(
        find.text('Could not save the change. Try again.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Weekly bar renders track and fill from zero through above target',
    (tester) async {
      final today = DateTime(2026, 12, 12);
      final db = OdinDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TrackerRepository(db, clock: () => today);
      await repo.create(
        TrackerDraft(
          title: 'Read',
          kind: TrackerKind.weekly,
          icon: TrackerIcon.book,
          unit: TrackerUnit.unitless,
          start: weekStart(today),
          target: 4,
        ),
      );
      final tracker = (await repo.read()).trackers.single;
      final boundary = GlobalKey();
      final accent = Color(accents['Emerald']!);
      for (var count = 0; count <= 5; count++) {
        if (count > 0) {
          await repo.setValue(
            tracker.id,
            localDay(weekStart(today), count - 1),
            true,
          );
        }
        final data = await repo.read();
        await tester.pumpWidget(
          MaterialApp(
            theme: obsidian(accent, false),
            home: Scaffold(
              body: RepaintBoundary(
                key: boundary,
                child: TrackerRow(
                  tracker: tracker,
                  day: today,
                  today: today,
                  data: data,
                  repository: repo,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final bar = find.byType(LinearProgressIndicator);
        final fraction = (count / 4).clamp(0, 1);
        expect(tester.widget<LinearProgressIndicator>(bar).value, fraction);
        final rect = tester.getRect(bar);
        final origin = tester.getTopLeft(find.byKey(boundary));
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final samples = await tester.runAsync(() async {
          final image = await render.toImage();
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final result = [
            for (final part in [.125, .375, .625, .875])
              bytes.getUint32(
                4 *
                    ((rect.center.dy - origin.dy).floor() * image.width +
                        (rect.left - origin.dx + rect.width * part).floor()),
              ),
          ];
          image.dispose();
          return result;
        });
        int rgba(Color color) => ((color.toARGB32() & 0xffffff) << 8) | 0xff;
        expect(samples, [
          for (var quarter = 0; quarter < 4; quarter++)
            rgba(quarter < count ? accent : OdinPalette.dark.progressTrack),
        ]);
      }
    },
  );

  test('v5 removes comment-only history and keeps mixed value operations and archive', () async {
    final folder = await Directory.systemTemp.createTemp('odin-v4-');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/database.sqlite');
    final old = _VersionFour(NativeDatabase(file));
    final today = DateTime(2026, 12, 8);
    final repo = TrackerRepository(old, clock: () => today);
    const title = 'Чтение · café · 日本語 · العربية · 🧑🏽‍🚀';
    await repo.create(
      TrackerDraft(
        title: title,
        kind: TrackerKind.numeric,
        icon: TrackerIcon.book,
        unit: TrackerUnit.unitless,
        start: localDay(today, -1),
      ),
    );
    final tracker = (await repo.read()).trackers.single;
    await repo.setValue(tracker.id, today, 1.25);
    final row =
        (await old.customSelect('SELECT * FROM tracker_entries').getSingle())
            .data;
    final entryId = row['id'] as String;
    await old.customStatement(
      "INSERT INTO sync_outbox VALUES ('comment', 'tracker.entry', '2026-12-08', NULL)",
    );
    await old.customStatement(
      "INSERT INTO tracker_events VALUES ('comment', 'entry', ?, ?, ?)",
      [
        entryId,
        jsonEncode(row),
        jsonEncode({...row, 'note': 'obsolete'}),
      ],
    );
    await old.customStatement(
      "UPDATE tracker_entries SET note = 'obsolete', revision = 'comment'",
    );
    final valueEdit = (await repo.setValue(tracker.id, today, 2.5))!;
    await old.customStatement(
      "INSERT INTO sync_outbox VALUES ('only', 'tracker.entry', '2026-12-08', NULL)",
    );
    final only = {
      ...row,
      'id': 'comment-only',
      'day': '2026-12-07',
      'value_json': null,
      'note': 'obsolete',
      'revision': 'only',
    };
    await old.customStatement(
      "INSERT INTO tracker_entries VALUES ('comment-only', ?, '2026-12-07', NULL, 'obsolete', 'only', 0)",
      [tracker.id],
    );
    await old.customStatement(
      "INSERT INTO tracker_events VALUES ('only', 'entry', 'comment-only', NULL, ?)",
      [jsonEncode(only)],
    );
    await repo.archive(tracker.id);
    await old.close();

    final db = OdinDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final upgraded = TrackerRepository(db, clock: () => today);
    final data = await upgraded.read();
    final archived = data.trackers.single;
    expect(archived.title, title);
    expect(archived.archived, today);
    expect(data.entry(archived, today)?.value, 2.5);
    expect(data.entry(archived, localDay(today, -1)), isNull);
    expect(
      (await db.customSelect('PRAGMA table_info(tracker_entries)').get()).map(
        (row) => row.data['name'],
      ),
      isNot(contains('note')),
    );
    expect(
      await db
          .customSelect(
            "SELECT id FROM sync_outbox WHERE id IN ('only', 'comment')",
          )
          .get(),
      isEmpty,
    );
    expect(
      await db
          .customSelect(
            "SELECT * FROM tracker_events WHERE before_json LIKE '%obsolete%' OR after_json LIKE '%obsolete%'",
          )
          .get(),
      isEmpty,
    );
    expect(await upgraded.undo(valueEdit), isTrue);
    expect((await upgraded.read()).entry(archived, today)?.value, 1.25);
  });
}
