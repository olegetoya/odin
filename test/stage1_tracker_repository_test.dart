import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odin/core/day.dart';
import 'package:odin/core/persistence/database.dart';
import 'package:odin/features/trackers/tracker.dart';
import 'package:odin/features/trackers/tracker_repository.dart';

class _V16 extends OdinDatabase {
  _V16(super.executor);
  @override
  int get schemaVersion => 16;
}

void main() {
  final monday = DateTime(2026, 12, 7);
  DateTime day(int offset) => localDay(monday, offset);
  TrackerDraft draft(
    TrackerKind kind, {
    DateTime? start,
    String? title,
    num? limit,
    int target = 2,
    int xp = 10,
    int weeklyXp = 30,
    Set<TrackerSetting>? edited,
  }) => TrackerDraft(
    title: title ?? kind.label,
    kind: kind,
    unit: kind.units.first,
    icon: title == null ? TrackerIcon.check : TrackerIcon.book,
    start: start ?? day(-10),
    limit: limit,
    target: target,
    completionXp: xp,
    weeklyXp: weeklyXp,
    editedSettings: edited,
  );

  test(
    'v16 upgrade preserves all tracker identities, raw facts and event history',
    () async {
      final folder = await Directory.systemTemp.createTemp('odin-stage1-test');
      addTearDown(() => folder.delete(recursive: true));
      final file = File('${folder.path}/fixture.sqlite');
      final old = _V16(NativeDatabase(file));
      final repo = TrackerRepository(old, clock: () => day(5));
      for (final (kind, value) in [
        (TrackerKind.daily, true),
        (TrackerKind.weekly, false),
        (TrackerKind.numeric, -1.5),
        (TrackerKind.counter, 0),
        (TrackerKind.duration, 0),
        (TrackerKind.rating, 10),
        (TrackerKind.time, 0),
        (TrackerKind.limit, 7),
      ]) {
        await repo.create(
          draft(kind, limit: kind == TrackerKind.limit ? 3 : null),
        );
        final tracker = (await repo.read()).trackers.last;
        await repo.setValue(tracker.id, day(0), value);
        if (kind == TrackerKind.counter) await repo.archive(tracker.id);
      }
      Future<Iterable<Object?>> facts(OdinDatabase db) async => [
        for (final select in [
          'SELECT * FROM trackers ORDER BY id',
          'SELECT * FROM tracker_goal_versions ORDER BY id',
          'SELECT id, tracker_id, day, value_json, revision, deleted FROM tracker_entries ORDER BY id',
          'SELECT * FROM tracker_events ORDER BY operation_id, record_id',
          'SELECT * FROM sync_outbox ORDER BY id',
        ])
          (await db.customSelect(select).get()).map((row) => row.data).toList(),
      ];
      final before = await facts(old);
      await old.close();
      for (var i = 0; i < 2; i++) {
        final next = OdinDatabase(NativeDatabase(file));
        try {
          expect(await facts(next), before);
          expect(
            (await next.customSelect('PRAGMA integrity_check').getSingle())
                .data
                .values
                .single,
            'ok',
          );
          expect(
            await next.customSelect('PRAGMA foreign_key_check').get(),
            isEmpty,
          );
        } finally {
          await next.close();
        }
      }
    },
  );

  test('stop persists across restart, splits at local midnight and undoes both days and carry', () async {
    final folder = await Directory.systemTemp.createTemp(
      'odin-stage1-stopwatch',
    );
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/fixture.sqlite');
    var now = DateTime(2026, 12, 7, 23, 58, 45);
    var db = OdinDatabase(NativeDatabase(file));
    var repo = TrackerRepository(db, clock: () => now);
    await repo.create(draft(TrackerKind.duration));
    await repo.create(draft(TrackerKind.duration, title: 'Second duration'));
    final [tracker, other] = (await repo.read()).trackers;
    await repo.setValue(tracker.id, day(0), 12);
    await repo.startDuration(tracker.id, day(-1));
    expect((await repo.read()).durationSessions, isEmpty);
    await Future.wait([
      repo.startDuration(tracker.id, day(0)),
      repo.startDuration(tracker.id, day(0)),
      repo.startDuration(other.id, day(0)),
    ]);
    final start = (await repo.read()).durationSessions[tracker.id]!;
    await expectLater(repo.archive(tracker.id), throwsStateError);
    expect(await repo.delete(tracker.id, archived: false), isFalse);
    await expectLater(repo.setValue(tracker.id, day(-1), 1), throwsStateError);
    await db.close();
    now = DateTime(2026, 12, 8, 0, 1, 21);
    db = OdinDatabase(NativeDatabase(file));
    addTearDown(db.close);
    repo = TrackerRepository(db, clock: () => now);
    var snapshot = await repo.read();
    final session = snapshot.durationSessions[tracker.id]!;
    expect(session.id, start.id);
    expect(repo.elapsedDuration(session), const Duration(seconds: 156));
    final stops = await Future.wait([
      repo.stopDuration(tracker.id, session),
      repo.stopDuration(tracker.id, session),
    ]);
    final operation = stops.map((s) => s.operation).nonNulls.single;
    snapshot = await repo.read();
    expect(snapshot.durationSessions.keys, [other.id]);
    expect(snapshot.value(tracker, day(0)), 13);
    expect(snapshot.value(tracker, day(1)), 1);
    expect(snapshot.durationCarry, {tracker.id});
    expect(await repo.undo(operation), isTrue);
    expect(await repo.undo(operation), isFalse);
    snapshot = await repo.read();
    expect(snapshot.value(tracker, day(0)), 12);
    expect(snapshot.value(tracker, day(1)), isNull);
    expect(snapshot.durationCarry, isEmpty);
    expect(snapshot.durationSessions.keys, [other.id]);
  });

  test('short elapsed carry accumulates, manual resets clear it and stale Stop cannot clear a new session', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var now = day(2);
    final repo = TrackerRepository(db, clock: () => now);
    await repo.create(draft(TrackerKind.duration));
    final tracker = (await repo.read()).trackers.single;
    Future<DurationSession> start() async {
      await repo.startDuration(tracker.id, now);
      return (await repo.read()).durationSessions[tracker.id]!;
    }

    var session = await start();
    expect((await repo.stopDuration(tracker.id, session)).operation, isNull);
    expect((await repo.read()).entry(tracker, now), isNull);
    session = await start();
    now = now.add(const Duration(seconds: 30));
    final short = (await repo.stopDuration(tracker.id, session)).operation!;
    expect((await repo.read()).entry(tracker, now), isNull);
    expect(await repo.undo(short), isTrue);
    expect((await repo.read()).durationCarry, isEmpty);

    final stale = session;
    for (var i = 0; i < 2; i++) {
      session = await start();
      expect((await repo.stopDuration(tracker.id, stale)).operation, isNull);
      now = now.add(const Duration(seconds: 35));
      await repo.stopDuration(tracker.id, session);
    }
    expect((await repo.read()).value(tracker, now), 1);
    expect((await repo.read()).durationCarry, {tracker.id});
    await repo.setValue(tracker.id, now, null);
    session = await start();
    now = now.add(const Duration(seconds: 50));
    final stopped = (await repo.stopDuration(tracker.id, session)).operation!;
    expect((await repo.read()).value(tracker, now), isNull);
    await repo.setValue(tracker.id, now, 0);
    expect(await repo.undo(stopped), isFalse);
    expect((await repo.read()).value(tracker, now), 0);
    expect((await repo.read()).durationCarry, isEmpty);
  });

  test('cap is per day, monotonic ticks survive wall changes and reboot fallback handles bad clocks', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var now = DateTime(2026, 12, 7, 23, 55);
    var boot = 'one', tick = 100000;
    TrackerRepository repository() => TrackerRepository(
      db,
      clock: () => now,
      deviceTick: () async => (id: boot, milliseconds: tick),
    );
    var repo = repository();
    await repo.create(draft(TrackerKind.duration));
    final tracker = (await repo.read()).trackers.single;
    await repo.setValue(tracker.id, now, 1439);
    await repo.startDuration(tracker.id, now);
    final session = (await repo.read()).durationSessions[tracker.id]!;
    now = DateTime(2026, 12, 8, 14);
    tick += const Duration(minutes: 7).inMilliseconds;
    repo = repository();
    final stop = await repo.stopDuration(tracker.id, session);
    expect(stop.capped, isTrue);
    expect(stop.clockAdjusted, isFalse);
    expect((await repo.read()).value(tracker, day(0)), 1440);
    expect((await repo.read()).value(tracker, day(1)), 2);
    expect((await repo.read()).durationCarry, isEmpty);
    for (final gap in [
      const Duration(minutes: 3),
      const Duration(days: -2),
      const Duration(days: 32),
    ]) {
      await repo.startDuration(tracker.id, now);
      final started = (await repo.read()).durationSessions[tracker.id]!;
      now = now.add(gap);
      boot += '2';
      tick = 100;
      repo = repository();
      final result = await repo.stopDuration(tracker.id, started);
      expect(result.clockAdjusted, gap.inDays != 0);
      expect(result.operation, gap.inDays == 0 ? isNotNull : isNull);
    }
    expect((await repo.read()).value(tracker, day(1)), 5);
  });

  test('legacy pending versions retain unrelated fields and stable IDs', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TrackerRepository(db, clock: () => day(3));
    await repo.create(draft(TrackerKind.weekly));
    final tracker = (await repo.read()).trackers.single;
    const insert =
        'INSERT INTO tracker_goal_versions VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0)';
    await db.customStatement(insert, [
      'pending',
      tracker.id,
      dayKey(day(7)),
      5,
      40,
      50,
      null,
      'legacy',
    ]);
    await repo.edit(
      tracker.id,
      draft(TrackerKind.weekly, target: 4, edited: {TrackerSetting.target}),
    );
    final snapshot = await repo.read();
    expect(snapshot.goal(tracker, day(-1))?.target, 2);
    expect(snapshot.goal(tracker, day(0))?.target, 4);
    final pending = snapshot.goal(tracker, day(7))!;
    expect(
      (pending.target, pending.completionXp, pending.weeklyXp),
      (4, 40, 50),
    );
    expect(
      (await db
              .customSelect(
                "SELECT id FROM tracker_goal_versions WHERE revision != 'legacy'",
              )
              .get())
          .map((r) => r.read<String>('id')),
      contains('pending'),
    );
    expect(
      await repo.edit(
        tracker.id,
        draft(TrackerKind.weekly, target: 4, edited: {TrackerSetting.target}),
      ),
      isNull,
    );
  });

  test('all eight kinds preserve identity and reopen editable fields, with daily and future-start versions', () async {
    final db = OdinDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    TrackerRepository repo() => TrackerRepository(db, clock: () => day(3));
    for (final kind in TrackerKind.values) {
      await repo().create(
        draft(kind, limit: kind == TrackerKind.limit ? 3 : null),
      );
      final before = (await repo().read()).trackers.last;
      final replacement = draft(
        kind,
        title: 'Edited ${kind.label}',
        target: 3,
        limit: kind == TrackerKind.limit ? 2 : null,
        xp: 20,
        weeklyXp: 45,
      );
      await repo().edit(before.id, replacement);
      final after = await repo().read();
      final edited = after.trackers.last;
      expect(
        (edited.id, edited.start, edited.kind, edited.unit),
        (before.id, before.start, before.kind, before.unit),
      );
      expect(
        (edited.title, edited.icon),
        (replacement.title, replacement.icon),
      );
      if (kind.habit) {
        expect(after.goal(edited, day(2))?.completionXp, 10);
        expect(after.goal(edited, day(3))?.completionXp, 20);
      }
      if (kind == TrackerKind.weekly) {
        expect(after.goal(edited, day(-1))?.weeklyXp, 30);
        expect(after.goal(edited, day(0))?.weeklyXp, 45);
      }
      if (kind == TrackerKind.limit) {
        expect(after.goal(edited, day(2))?.limit, 3);
        expect(after.goal(edited, day(3))?.limit, 2);
      }
    }
    await repo().create(draft(TrackerKind.limit, start: day(10), limit: 3));
    final future = (await repo().read()).trackers.last;
    await repo().edit(
      future.id,
      draft(TrackerKind.limit, start: day(10), limit: 4),
    );
    final result = await repo().read();
    expect(result.goal(future, day(3)), isNull);
    expect(result.goals[future.id]!.single.effective, day(10));
    expect(result.goal(future, day(10))?.limit, 4);
  });
}
