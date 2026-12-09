import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odin/core/day.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/insights/analytics_widget.dart';
import 'package:odin/features/insights/statistics.dart';
import 'package:odin/features/reviews/review_repository.dart';
import 'package:odin/features/reviews/review_workspace.dart';
import 'package:odin/features/tasks/task.dart';
import 'package:odin/features/tasks/task_repository.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

class _V10 extends OdinDatabase {
  _V10(super.executor);
  @override
  int get schemaVersion => 10;
}

TrackerDraft legacy(String name, DateTime first) => TrackerDraft(
  title: name,
  kind: TrackerKind.boolean,
  icon: TrackerIcon.check,
  unit: TrackerUnit.unitless,
  start: first,
);

void main() {
  test('v11 archives legacy Boolean with same-day data and preserves pins on reopen', () async {
    final folder = await Directory.systemTemp.createTemp('odin-polish-v11-');
    addTearDown(() => folder.delete(recursive: true));
    final file = File.fromUri(folder.uri.resolve('odin.sqlite'));
    final today = localDay(DateTime.now());
    final first = localDay(today, -3);
    var clock = today;
    final old = _V10(NativeDatabase(file));
    final previous = TrackerRepository(old, clock: () => clock);
    await previous.create(legacy('Active legacy', first));
    await previous.create(legacy('Old archive', first));
    final [active, archived] = (await previous.read()).trackers;
    final firstMark = await previous.setValue(active.id, first, false);
    await previous.setValue(active.id, today, true);
    clock = first;
    final archiveOperation = await previous.archive(archived.id);
    await TaskRepository(old).add(today, [const TaskDraft('Keep')]);
    await old.save('accent', 71);
    final pins = '[{"trackerId":"${active.id}","kind":"bar"}]';
    await old.customStatement(
      'INSERT INTO analytics_preferences VALUES (?, ?)',
      ['pins', pins],
    );
    await old.close();

    for (var pass = 0; pass < 2; pass++) {
      final current = OdinDatabase(NativeDatabase(file));
      try {
        final repo = TrackerRepository(current, clock: () => today);
        final data = await repo.read();
        expect(data.trackers.map((tracker) => tracker.id), [
          active.id,
          archived.id,
        ]);
        expect(data.trackers.map((tracker) => tracker.archived), [
          today,
          first,
        ]);
        expect(data.entry(active, today)?.value, true);
        expect(data.entry(active, first)?.value, false);
        expect(data.entries[active.id], hasLength(2));
        expect(data.entries[archived.id], isNull);
        expect(await repo.toggle(active.id, today), isNull);
        expect(await repo.setValue(active.id, first, null), isNull);
        expect(await repo.undo(firstMark!), isFalse);
        expect(await repo.undo(archiveOperation!), isFalse);
        await expectLater(
          repo.create(legacy('Forbidden', first)),
          throwsArgumentError,
        );
        expect((await current.preferences())['accent'], 71);
        expect(
          (await current
                  .customSelect(
                    "SELECT value FROM analytics_preferences WHERE name = 'pins'",
                  )
                  .getSingle())
              .read<String>('value'),
          pins,
        );
        expect(
          (await TaskRepository(current).read()).on(today).single.title,
          'Keep',
        );
        final facts = await ReviewWorkspace(
          TaskRepository(current),
          repo,
          ReviewRepository(current),
        ).read();
        final date = localDay(today, 1);
        final stats = Statistics(facts, date);
        final source = WidgetSource.tracker(data.trackers.first);
        expect(
          source.value(stats, (
            start: today,
            end: today,
          ), WidgetMeasure.positive),
          1,
        );
        expect(
          source.value(stats, (start: date, end: date), WidgetMeasure.positive),
          isNull,
        );
      } finally {
        await current.close();
      }
    }

    final current = OdinDatabase(NativeDatabase(file));
    addTearDown(current.close);
    await current.customStatement(
      """INSERT INTO trackers (id, title, kind, icon, unit, start_day, position, revision, deleted)
         VALUES ('imported', 'Imported', 'boolean', 'check', 'unitless', ?, 5, 'legacy', 0)""",
      [dayKey(today)],
    );
    final imported = (await TrackerRepository(current).read()).trackers.last;
    expect(imported.id, 'imported');
    expect(imported.archived, today);
  });
}
