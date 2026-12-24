import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/stamp_clock.dart';

import '../support/test_database.dart';

void main() {
  test('gives the current time in milliseconds when it moves forward', () {
    var now = DateTime.utc(2026, 12, 24, 10);
    final clock = StampClock(() => now);
    expect(clock.next(), now.millisecondsSinceEpoch);
    now = now.add(const Duration(seconds: 1));
    expect(clock.next(), now.millisecondsSinceEpoch);
  });

  test('stays strictly increasing when the time stands still or goes back', () {
    var now = DateTime.utc(2026, 12, 24, 10);
    final clock = StampClock(() => now);
    final first = clock.next();
    expect(clock.next(), first + 1);
    now = now.subtract(const Duration(hours: 1));
    expect(clock.next(), first + 2);
  });

  test('moves past stamps observed from other phones', () {
    final now = DateTime.utc(2026, 12, 24, 10);
    final clock = StampClock(() => now);
    final ahead = now.millisecondsSinceEpoch + 60000;
    clock.observe(ahead);
    expect(clock.next(), ahead + 1);
    clock.observe(ahead - 5000);
    expect(clock.next(), ahead + 2);
  });

  test('is seeded with the highest stamp in the database', () async {
    final db = testDatabase();
    addTearDown(db.close);
    final now = DateTime.utc(2026, 12, 24, 10);
    final ahead = now.millisecondsSinceEpoch + 1000;
    await db.customStatement(
      'INSERT INTO places (id, name, name_key, last_used_at, updated_at, '
      'name_at, parent_at, deleted_changed_at) '
      "VALUES ('p', 'Box', 'box', 1, $ahead, 1, 1, 1)",
    );
    final clock = StampClock(() => now);
    await clock.seedFrom(db);
    expect(clock.next(), ahead + 1);
  });
}
