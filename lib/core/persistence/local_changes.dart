import 'package:drift/drift.dart';

import 'database.dart';

extension LocalChanges on OdinDatabase {
  Stream<T> watchLocal<T>(String? table, Future<T> Function() read) =>
      Stream<void>.multi((controller) {
        final changes =
            tableUpdates(
              table == null
                  ? const TableUpdateQuery.any()
                  : TableUpdateQuery.onTableName(table),
            ).listen(
              controller.add,
              onError: controller.addError,
              onDone: controller.close,
            );
        controller.onCancel = changes.cancel;
        controller.add(null);
      }).asyncMap((_) => read());
}
