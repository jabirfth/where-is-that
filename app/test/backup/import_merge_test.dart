import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/backup/export_format.dart';

import 'backup_harness.dart';

/// data-model.md, ImportRules.merge: importing onto a phone with data.
void main() {
  late BackupPhone a;
  late BackupPhone b;

  setUp(() {
    a = BackupPhone();
    // B's clock runs later: its changes are newer than A's.
    b = BackupPhone(start: DateTime.utc(2027, 1, 5));
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  Future<File> exportA() async =>
      a.exporter.run(await a.exporter.plan(PhotoChoice.compressed));

  Future<void> importOnB(File file) async =>
      b.importer.apply(await b.importer.read(file));

  Future<String?> nameOnB(String id) async =>
      (await b.items.watchItem(id).first)?.name;

  test('a record renamed after the export keeps its newer name', () async {
    final id = await a.record(name: 'Drill');
    final file = await exportA();
    await importOnB(await _copy(file, a));
    await b.items.rename(id, 'Cordless drill');
    await importOnB(file);
    expect(await nameOnB(id), 'Cordless drill');
  });

  test(
    'a record only on the phone stays; one only in the file is added',
    () async {
      final mine = await b.record(name: 'Only on B');
      final theirs = await a.record(name: 'Only on A');
      await importOnB(await exportA());
      expect(await nameOnB(mine), 'Only on B');
      expect(await nameOnB(theirs), 'Only on A');
    },
  );

  test('a deletion in the file removes an older live copy only', () async {
    final gone = await a.record(name: 'Gone');
    final kept = await a.record(name: 'Kept');
    await importOnB(await exportA());
    expect(await nameOnB(gone), 'Gone');

    // A deletes both; then B changes one, later than the deletion.
    await a.items.delete(gone);
    await a.items.delete(kept);
    final file = await exportA();
    await b.items.rename(kept, 'Kept, renamed on B');
    await importOnB(file);

    expect(await nameOnB(gone), isNull);
    expect(await nameOnB(kept), 'Kept, renamed on B');
  });

  test('an item under a place removed on the phone keeps a place', () async {
    final garage = await a.places.findOrCreate('Garage');
    final shelf = await a.places.findOrCreate('Shelf', parentId: garage.id);
    final id = await a.record(name: 'Paint', placeId: shelf.id);
    final file = await exportA();
    await importOnB(await _copy(file, a));
    // B removes the shelf after the export; the file still has it live.
    await b.places.remove(shelf.id);
    await importOnB(file);
    final view = await b.items.watchItem(id).first;
    expect(view!.placeId, isNotNull); // Rule 4: never left without a place.
    expect(view.placePath, ['Garage']);
  });

  test('an item with a local photo keeps it', () async {
    final id = await a.record(name: 'Lamp');
    final file = await exportA();
    await importOnB(await _copy(file, a));
    final before = await b.photoBytesByItem();
    // A new photo file stays as it is when the same file comes again.
    await importOnB(file);
    expect(await b.photoBytesByItem(), before);
    expect(before.keys, [id]);
  });

  test('ImportPlan counts the records on both sides', () async {
    final garage = await a.places.findOrCreate('Garage');
    final shared = await a.record(name: 'Shared', placeId: garage.id);
    await importOnB(await _copy(await exportA(), a));
    await a.record(name: 'New on A');
    await b.record(name: 'New on B');

    final plan = await b.importer.read(await exportA());
    expect(plan.phoneHasData, isTrue);
    expect(plan.onBoth, 2); // The shared item and the garage.
    expect(plan.items, 2);
    await b.importer.discard(plan.file);
    expect(shared, isNotEmpty);
  });
}

/// A copy of [file], so that the original survives an import that deletes
/// the picked copy.
Future<File> _copy(File file, BackupPhone phone) async =>
    file.copy('${file.path}.copy-${DateTime.now().microsecondsSinceEpoch}');
