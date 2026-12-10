import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odin/core/persistence/database.dart';

class _V11 extends OdinDatabase {
  _V11(super.executor);
  @override
  int get schemaVersion => 11;
}

void main() {
  test(
    'v12 removes retired trackers and their analytics dependencies',
    () async {
      final folder = await Directory.systemTemp.createTemp('odin-v12-');
      addTearDown(() => folder.delete(recursive: true));
      final file = File.fromUri(folder.uri.resolve('odin.sqlite'));
      final old = _V11(NativeDatabase(file));
      for (final (id, kind) in [('retired', 'boolean'), ('keep', 'daily')]) {
        await old.customStatement(
          "INSERT INTO trackers VALUES (?, ?, ?, 'check', 'unitless', '2026-01-01', NULL, 0, 'r', 0)",
          [id, id, kind],
        );
        await old.customStatement(
          "INSERT INTO tracker_entries VALUES (?, ?, '2026-01-01', 'true', 'r', 0)",
          [id, id],
        );
      }
      final saved = {
        'id': 'saved',
        'source': 'tracker:keep',
        'galleryPreset': 'keep:key',
      };
      final placement = {'id': 'saved', 'width': 'full', 'period': 'month'};
      final pin = {'id': 'pin-keep', 'definition': 'saved'};
      final preferences = {
        'computed.sources': [
          {'id': 'invalid', 'left': 'tracker:retired', 'right': 'tracker:keep'},
        ],
        'widget.definitions': [
          {'id': 'bad', 'source': 'computed:invalid', 'view': 'goal'},
          saved,
        ],
        'widget.placements.windows': [
          {'id': 'bad'},
          placement,
        ],
        'overview.order.windows': ['widget:bad', 'panel:tasks', 'widget:saved'],
        'pins': [
          {'id': 'pin-bad', 'tracker': 'retired'},
          {'id': 'pin-goal', 'definition': 'bad'},
          pin,
        ],
      };
      for (final entry in preferences.entries) {
        await old.customStatement(
          'INSERT INTO analytics_preferences VALUES (?, ?)',
          [entry.key, jsonEncode(entry.value)],
        );
      }
      await old.save('accent', 71);
      await old.close();

      for (var pass = 0; pass < 2; pass++) {
        final current = OdinDatabase(NativeDatabase(file));
        try {
          expect(
            (await current.customSelect('PRAGMA integrity_check').getSingle())
                .data
                .values
                .single,
            'ok',
          );
          expect(
            (await current.customSelect('SELECT id FROM trackers').getSingle())
                .data['id'],
            'keep',
          );
          expect(
            (await current
                    .customSelect('SELECT id FROM tracker_entries')
                    .getSingle())
                .data['id'],
            'keep',
          );
          expect((await current.preferences())['accent'], 71);
          final actual = {
            for (final row
                in await current
                    .customSelect('SELECT * FROM analytics_preferences')
                    .get())
              row.read<String>('name'): jsonDecode(row.read<String>('value')),
          };
          expect(actual, {
            'computed.sources': [],
            'widget.definitions': [saved],
            'widget.placements.windows': [placement],
            'overview.order.windows': ['panel:tasks', 'widget:saved'],
            'pins': [pin],
          });
        } finally {
          await current.close();
        }
      }
    },
  );
}
