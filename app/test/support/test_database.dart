import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:whereisthat/data/database.dart';

/// A fresh in-memory database. Close it with `addTearDown(db.close)`.
AppDatabase testDatabase() {
  // Several databases may be open at once across tests; that is intended.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  // Synchronous stream closing leaves no timer behind in widget tests.
  return AppDatabase(
    DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ),
  );
}
