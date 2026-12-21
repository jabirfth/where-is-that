import 'package:flutter_test/flutter_test.dart';

import '../support/test_database.dart';

void main() {
  test('opens the schema and runs a query with SQLite', () async {
    final db = testDatabase();
    addTearDown(db.close);

    expect(await db.select(db.items).get(), isEmpty);
    final version = await db
        .customSelect('SELECT sqlite_version() AS v')
        .getSingle();
    expect(version.read<String>('v'), isNotEmpty);
  });
}
