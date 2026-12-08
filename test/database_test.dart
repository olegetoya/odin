import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odin/core/persistence/database.dart';

void main() {
  test(
    'Initial migration is durable and repeated opening preserves preferences',
    () async {
      final dir = await Directory.systemTemp.createTemp('odin-db-test');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/test.sqlite');
      var db = OdinDatabase(NativeDatabase(file));
      expect(await db.preferences(), isEmpty);
      await db.save('accent', 123);
      await db.save('accent', 456);
      await db.close();
      db = OdinDatabase(NativeDatabase(file));
      expect(await db.preferences(), {'accent': 456});
      await db.customStatement('PRAGMA user_version=999');
      await db.close();
      db = OdinDatabase(NativeDatabase(file));
      addTearDown(db.close);
      await expectLater(db.preferences(), throwsA(isA<UnsupportedError>()));
    },
  );
}
