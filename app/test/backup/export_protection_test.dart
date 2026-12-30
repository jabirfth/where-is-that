import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/backup/export_format.dart';
import 'package:whereisthat/crypto/key_envelope.dart' show WrongSecret;
import 'package:whereisthat/crypto/secret.dart';
import 'package:whereisthat/sync/codec.dart';

import '../support/crypto.dart';
import 'backup_harness.dart';
import 'export_fixtures.dart';

/// User Story 3: a protected file (data-model.md, "Protection").
void main() {
  const kdf = FastKdf();
  const passphrase = 'a long enough passphrase';
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('export_protect_'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<File> protectedFile({String name = 'protected.wit'}) async {
    final (header, key) = await protectedHeader(kdf, passphrase: passphrase);
    return writeExport(dir, name: name, header: header, key: key);
  }

  Future<Object?> readAll(File file, String secret) async {
    await readExport(file, passphrase: Passphrase(secret), kdf: kdf);
    return null;
  }

  test('a protected round trip', () async {
    final file = await protectedFile();
    final (reader, data, photos) = await readExport(
      file,
      passphrase: Passphrase(passphrase),
      kdf: kdf,
    );
    expect(reader.header.isProtected, isTrue); // Header.protection
    expect(data.records.items, sampleRecords.items);
    expect(data.records.places, sampleRecords.places);
    expect(data.photos, sampleData().photos);
    for (var i = 0; i < samplePhotos.length; i++) {
      expect(photos[i].$1, samplePhotos[i].$1);
      expect(photos[i].$2, samplePhotos[i].$2);
    }
  });

  test('the header shows the date and protection, and no count', () async {
    final file = await protectedFile();
    final reader = await ExportReader.open(file);
    addTearDown(reader.close);
    expect(reader.header.madeAt, plainHeader().madeAt);
    expect(reader.isLocked, isTrue);
    expect(reader.readData, throwsStateError);

    final bytes = file.readAsBytesSync();
    final length = ByteData.sublistView(bytes, 5, 9).getUint32(0);
    final json = Codec.decode(Uint8List.sublistView(bytes, 9, 9 + length));
    expect(json.keys.toSet(), {
      'format',
      'madeAt',
      'appVersion',
      'photos',
      'protection',
    });
    final protection = json['protection']! as Map<String, Object?>;
    expect(protection.keys.toSet(), {'kdf', 'salt', 'keyId', 'check'});
    // Protection.key: the standard costs of increment 5.
    expect(protection['kdf'], {
      'memoryKiB': 19456,
      'iterations': 2,
      'parallelism': 1,
    });
  });

  test('no name and no image can be read without the passphrase', () async {
    final phone = BackupPhone();
    addTearDown(phone.close);
    final names = <String>[];
    for (var i = 0; i < 10; i++) {
      final place = await phone.places.findOrCreate('Cupboard number $i');
      final item = 'Hidden thing number $i';
      await phone.record(name: item, placeId: place.id);
      names
        ..add(place.name)
        ..add(item);
    }
    for (final choice in PhotoChoice.values) {
      final plan = await phone.exporter.plan(choice);
      final file = await phone.exporter.run(plan, passphrase: passphrase);
      final text = latin1.decode(file.readAsBytesSync());
      for (final name in names) {
        expect(text, isNot(contains(name)), reason: name);
      }
      // No JPEG start (SOI then the JFIF APP0 marker) and no JFIF tag.
      expect(text, isNot(contains('\xFF\xD8\xFF\xE0')));
      expect(text, isNot(contains('JFIF')));
      // With the passphrase, everything is there.
      final (_, data, photos) = await readExport(
        file,
        passphrase: Passphrase(passphrase),
        kdf: kdf,
      );
      expect(data.liveItems, 10);
      expect(photos, hasLength(10));
    }
  });

  test('a wrong passphrase is WrongSecret, not damage', () async {
    final file = await protectedFile();
    final reader = await ExportReader.open(file);
    addTearDown(reader.close);
    await expectLater(
      reader.unlock(Passphrase('not the passphrase'), kdf),
      throwsA(isA<WrongSecret>()),
    );
    expect(reader.isLocked, isTrue);
    // The owner can try again.
    await reader.unlock(Passphrase(passphrase), kdf);
    expect((await reader.readData()).liveItems, 1);
  });

  test('a flipped byte in any sealed body is damage', () async {
    final file = await protectedFile();
    final whole = file.readAsBytesSync();
    final offsets = entryOffsets(whole);
    // Inside each entry body: data, each photo after its ID, the end.
    final positions = <int>[
      offsets[4] + 5 + 30,
      for (var i = 5; i < 8; i++) ...[
        offsets[i] + 5 + 1 + 3 + 20,
        offsets[i + 1] - 1,
      ],
      offsets[8] + 5 + 25,
      whole.length - 1,
    ];
    for (final at in positions) {
      final copy = Uint8List.fromList(whole)..[at] ^= 0x01;
      final damaged = File('${dir.path}/flipped.wit')..writeAsBytesSync(copy);
      expect(
        () => readAll(damaged, passphrase),
        throwsA(isA<DamagedExport>()),
        reason: 'byte $at',
      );
    }
  });

  test('two Photo entries swapped are damage', () async {
    final file = await protectedFile();
    final whole = file.readAsBytesSync();
    final o = entryOffsets(whole);
    final swapped = [
      ...whole.sublist(0, o[5]),
      ...whole.sublist(o[6], o[7]),
      ...whole.sublist(o[5], o[6]),
      ...whole.sublist(o[7]),
    ];
    final damaged = File('${dir.path}/swapped.wit')..writeAsBytesSync(swapped);
    expect(() => readAll(damaged, passphrase), throwsA(isA<DamagedExport>()));
  });

  test('a passphrase under 12 characters is refused', () async {
    expect(
      () => ExportProtection.create(Passphrase.strong('short one'), kdf),
      throwsA(isA<WeakPassphrase>()),
    );
    final phone = BackupPhone();
    addTearDown(phone.close);
    await phone.record(name: 'Drill');
    final plan = await phone.exporter.plan(PhotoChoice.compressed);
    await expectLater(
      phone.exporter.run(plan, passphrase: 'eleven char'),
      throwsA(isA<WeakPassphrase>()),
    );
    expect(phone.cacheFiles('exports'), isEmpty);
  });

  test('each entry adds exactly 48 bytes (Protection.overhead)', () async {
    final plain = await writeExport(dir, name: 'plain.wit');
    final sealed = await protectedFile();
    List<int> lengths(File f) {
      final offsets = entryOffsets(f.readAsBytesSync());
      return [
        for (var i = 4; i < offsets.length - 1; i++)
          offsets[i + 1] - offsets[i],
      ];
    }

    final a = lengths(plain);
    final b = lengths(sealed);
    expect(b, hasLength(a.length));
    for (var i = 0; i < a.length; i++) {
      expect(b[i] - a[i], 48, reason: 'entry $i');
    }
  });

  test('a protected export imports identically with its passphrase', () async {
    final a = BackupPhone();
    final b = BackupPhone(start: DateTime.utc(2027, 1, 5));
    addTearDown(() async {
      await a.close();
      await b.close();
    });
    await a.seedFast(30, placeCount: 10, withPhotos: 5);
    final file = await a.exporter.run(
      await a.exporter.plan(PhotoChoice.original),
      passphrase: passphrase,
    );

    final locked = await b.importer.read(file);
    expect(locked.locked, isTrue);
    expect(locked.header.isProtected, isTrue);
    expect(locked.items, 0, reason: 'no count before the passphrase');
    await expectLater(
      b.importer.read(file, passphrase: Passphrase('a wrong passphrase')),
      throwsA(isA<WrongSecret>()),
    );
    expect((await b.records()).items, isEmpty);

    final plan = await b.importer.read(
      file,
      passphrase: Passphrase(passphrase),
    );
    expect(plan.items, 30);
    await b.importer.apply(plan);
    expect((await b.records()).items, (await a.records()).items);
    expect((await b.records()).places, (await a.records()).places);
    expect(await b.photoBytesByItem(), await a.photoBytesByItem());
  });
}
