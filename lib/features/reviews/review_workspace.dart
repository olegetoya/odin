import '../../core/day.dart';
import '../../core/persistence/local_changes.dart';
import '../tasks/task_repository.dart';
import '../trackers/tracker_repository.dart';
import 'review_facts.dart';
import 'review_repository.dart';

class ReviewWorkspace {
  ReviewWorkspace(this.tasks, this.trackers, this.reviews);

  final TaskRepository tasks;
  final TrackerRepository trackers;
  final ReviewRepository reviews;

  Future<ReviewFacts> read() => reviews.db.transaction(
    () async => ReviewFacts(
      await tasks.read(),
      await trackers.read(),
      await reviews.read(),
    ),
  );

  Stream<ReviewFacts> watch() => reviews.db.watchLocal(null, read);

  Stream<ReviewFacts> observe(DateTime today) async* {
    await reviews.observe(today);
    yield* watch();
  }

  /// Records a full review for a day that has started.
  Future<bool> finishDay(DateTime date, DateTime today) =>
      reviews.db.transaction(() async {
        if (localDay(date).isAfter(localDay(today))) return false;
        return reviews.completeDaily(date);
      });
}
