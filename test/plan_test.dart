import 'package:flutter_test/flutter_test.dart';
import 'package:odin/core/day.dart';

void main() {
  test('ISO week crosses the new year on Monday', () {
    expect(weekStart(DateTime(2027, 1, 1, 23)), DateTime(2026, 12, 28));
  });
}
