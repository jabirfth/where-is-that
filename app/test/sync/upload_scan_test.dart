import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/crypto/seal.dart';

import 'photo_harness.dart';

/// SC-001 and FR-013: once encryption is on, nothing readable reaches the
/// cloud: no item or place name, no note, no photo, no passphrase or code.
void main() {
  late PhotoPhone a;

  setUp(() {
    a = PhotoPhone();
    addTearDown(a.close);
  });

  const passphrase = 'correct horse battery staple';

  /// [text] in [bytes], as they are or gzip-inflated.
  bool holds(Uint8List bytes, List<int> needle) {
    bool contains(List<int> hay) {
      outer:
      for (var i = 0; i + needle.length <= hay.length; i++) {
        for (var j = 0; j < needle.length; j++) {
          if (hay[i + j] != needle[j]) continue outer;
        }
        return true;
      }
      return false;
    }

    if (contains(bytes)) return true;
    try {
      return contains(gzip.decode(bytes));
    } on Object {
      return false;
    }
  }

  test('every byte written after switching on, and every file left, is '
      'unreadable without the key', () async {
    final names = <String>[];
    for (var i = 0; i < 20; i++) {
      final id = await a.record();
      final name = 'Item-name-$i-zebra';
      await a.items.rename(id, name);
      final place = await a.places.findOrCreate('Place-name-$i-okapi');
      await a.items.move(id, place.id);
      names
        ..add(name)
        ..add('Place-name-$i-okapi');
    }
    await a.connect();
    await a.syncAll();
    expect(
      a.cloud.everyWrite.any((w) => holds(w.$2, utf8.encode(names.first))),
      isTrue,
      reason: 'the scan finds names in plain files',
    );

    final pending = await a.encryption.prepare(passphrase);
    final code = pending.code.text;
    await a.encryption.commit(pending);
    final from = a.cloud.everyWrite.length;
    await a.syncAll();

    // Changes made with encryption on (US1-5).
    final added = await a.record();
    await a.items.rename(added, 'Later-item-giraffe');
    names.add('Later-item-giraffe');
    final recent = await a.items.watchRecent().first;
    await a.items.rename(recent.last.id, 'Renamed-item-lynx');
    names.add('Renamed-item-lynx');
    final moved = await a.places.findOrCreate('Moved-place-ibex');
    names.add('Moved-place-ibex');
    await a.items.move(recent[1].id, moved.id);
    await a.items.delete(recent[2].id);
    await a.syncAll();

    final jpegs = [
      for (final (_, photo) in a.cloud.photoWrites)
        photo.bytes.sublist(photo.bytes.length - 24, photo.bytes.length - 2),
    ];
    final needles = [
      for (final n in names) utf8.encode(n),
      utf8.encode(passphrase),
      utf8.encode(code),
      utf8.encode(code.replaceAll('-', '')),
      ...jpegs,
    ];

    final written = [
      for (final w in a.cloud.everyWrite.skip(from))
        // Envelopes are plain by design: they hold only wrapped keys.
        if (!w.$1.startsWith('keys-')) w,
    ];
    expect(written, isNotEmpty);
    for (final (name, bytes) in written) {
      expect(Seal.isSealed(bytes), isTrue, reason: name);
    }
    final left = <(String, Uint8List)>[
      for (final e in a.cloud.files.entries) (e.key, e.value),
      for (final e in a.cloud.photos.entries) ('photo-${e.key}', e.value.bytes),
    ];
    for (final (name, bytes) in left) {
      if (!name.startsWith('keys-')) {
        expect(Seal.isSealed(bytes), isTrue, reason: name);
      }
    }
    for (final (name, bytes) in [...written, ...left]) {
      for (final needle in needles) {
        expect(holds(bytes, needle), isFalse, reason: '$name holds a secret');
      }
    }

    // The phone's key vault holds the key, never the passphrase or code.
    for (final ring in a.vault.rings.values) {
      final text = jsonEncode(ring.toJson());
      expect(text, isNot(contains(passphrase)));
      expect(text, isNot(contains(code)));
    }
  });
}
