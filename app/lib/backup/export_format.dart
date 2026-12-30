import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

import '../crypto/data_key.dart';
import '../crypto/kdf.dart';
import '../crypto/key_envelope.dart' show WrongSecret;
import '../crypto/secret.dart';
import '../crypto/seal.dart';
import '../sync/apart.dart';
import '../sync/codec.dart';
import '../sync/snapshot.dart';

/// The app version written in each export; kept equal to `pubspec.yaml`
/// by a test.
const exportAppVersion = '0.7.0';

/// The file is not an export of this app: its first bytes are not `WITX`.
class NotAnExport implements Exception {
  const NotAnExport();

  @override
  String toString() => 'NotAnExport';
}

/// The file comes from a newer version of the app.
class NewerExport implements Exception {
  const NewerExport(this.format);

  final int format;

  @override
  String toString() => 'NewerExport($format)';
}

/// The file is damaged or was cut short.
class DamagedExport implements Exception {
  const DamagedExport(this.reason);

  final String reason;

  @override
  String toString() => 'DamagedExport($reason)';
}

/// How photos are written (data-model.md, "Photo entry").
enum PhotoChoice { compressed, original }

/// The passphrase protection of a file (data-model.md, "Protection").
@immutable
final class ExportProtection {
  const ExportProtection({
    required this.kdf,
    required this.salt,
    required this.keyId,
    required this.check,
  });

  static const saltLength = 16;

  final Argon2Params kdf;
  final Uint8List salt;
  final KeyId keyId;

  /// The seal of an empty body named `check`.
  final Uint8List check;

  /// A new protection for [passphrase]: a random salt and key identity.
  /// Returns the file key with it. The passphrase is not kept.
  static Future<(ExportProtection, DataKey)> create(
    Passphrase passphrase,
    Kdf kdf, {
    Argon2Params params = Argon2Params.standard,
  }) async {
    final salt = randomBytes(saltLength);
    final key = DataKey(
      KeyId.random(),
      await kdf.argon2id(passphrase.bytes, salt, params),
    );
    final check = Seal.seal(Uint8List(0), key, SealKind.export, _checkName);
    return (
      ExportProtection(kdf: params, salt: salt, keyId: key.id, check: check),
      key,
    );
  }

  /// The file key for [passphrase]. Throws [WrongSecret] when it does not
  /// open [check].
  Future<DataKey> unlock(Passphrase passphrase, Kdf kdf) async => checked(
    DataKey(keyId, await kdf.argon2id(passphrase.bytes, salt, this.kdf)),
  );

  /// [key] when it opens [check]. Throws [WrongSecret] otherwise.
  DataKey checked(DataKey key) {
    final Uint8List opened;
    try {
      opened = Seal.open(
        check,
        KeyRing.empty.add(key),
        SealKind.export,
        _checkName,
      );
    } on DamagedSeal {
      throw const WrongSecret();
    } on MissingKey {
      throw const DamagedExport('check names another key');
    }
    if (opened.isNotEmpty) throw const DamagedExport('check not empty');
    return key;
  }

  Map<String, Object?> toJson() => {
    'kdf': {
      'memoryKiB': kdf.memoryKiB,
      'iterations': kdf.iterations,
      'parallelism': kdf.parallelism,
    },
    'salt': encodeBase64Url(salt),
    'keyId': keyId.text,
    'check': encodeBase64Url(check),
  };

  /// Throws [DamagedExport].
  static ExportProtection fromJson(Object? json) => _guard('protection', () {
    final map = json! as Map<String, Object?>;
    final kdf = map['kdf']! as Map<String, Object?>;
    final params = Argon2Params(
      memoryKiB: kdf['memoryKiB']! as int,
      iterations: kdf['iterations']! as int,
      parallelism: kdf['parallelism']! as int,
    );
    // Costs below the floor, or so high that they would stall the phone.
    if (!params.meetsFloor) throw const DamagedExport('key costs');
    final salt = decodeBase64Url(map['salt']! as String);
    if (salt.length != saltLength) throw const DamagedExport('salt');
    return ExportProtection(
      kdf: params,
      salt: salt,
      keyId: KeyId.fromText(map['keyId']! as String),
      check: decodeBase64Url(map['check']! as String),
    );
  });
}

/// The readable header (data-model.md, "Header"). It holds no name and no
/// count, so a protected file shows only its date before the passphrase.
@immutable
final class ExportHeader {
  const ExportHeader({
    required this.format,
    required this.madeAt,
    required this.appVersion,
    required this.photos,
    this.protection,
  });

  static const currentFormat = 1;

  final int format;

  /// UTC milliseconds when the export started.
  final int madeAt;
  final String appVersion;
  final PhotoChoice photos;
  final ExportProtection? protection;

  bool get isProtected => protection != null;

  DateTime get madeAtTime =>
      DateTime.fromMillisecondsSinceEpoch(madeAt, isUtc: true);

  Map<String, Object?> toJson() => {
    'format': format,
    'madeAt': madeAt,
    'appVersion': appVersion,
    'photos': photos.name,
    'protection': protection?.toJson(),
  };

  /// Throws [NewerExport] or [DamagedExport].
  static ExportHeader fromJson(Map<String, Object?> json) {
    final format = json['format'];
    if (format is int && format > currentFormat) throw NewerExport(format);
    return _guard('header', () {
      if (format != currentFormat) throw const DamagedExport('header format');
      final photos = PhotoChoice.values.asNameMap()[json['photos']! as String];
      if (photos == null) throw const DamagedExport('photo choice');
      final protection = json['protection'];
      return ExportHeader(
        format: format! as int,
        madeAt: json['madeAt']! as int,
        appVersion: json['appVersion']! as String,
        photos: photos,
        protection: protection == null
            ? null
            : ExportProtection.fromJson(protection),
      );
    });
  }
}

/// One photo listed in the Data entry, in the order of the Photo entries.
@immutable
final class PhotoInfo {
  const PhotoInfo({
    required this.id,
    required this.size,
    required this.sha256,
    required this.ext,
  });

  final String id;

  /// Size and hex SHA-256 of the plain photo bytes.
  final int size;
  final String sha256;

  /// The photo file extension, such as `.jpg`.
  final String ext;

  Map<String, Object?> toJson() => {
    'id': id,
    'size': size,
    'sha256': sha256,
    'ext': ext,
  };

  static final _hex = RegExp(r'^[0-9a-f]{64}$');
  static final _ext = RegExp(r'^\.[a-z0-9]{1,8}$');

  /// Throws [DamagedExport].
  static PhotoInfo fromJson(Object? json) => _guard('photo list', () {
    final map = json! as Map<String, Object?>;
    final info = PhotoInfo(
      id: map['id']! as String,
      size: map['size']! as int,
      sha256: map['sha256']! as String,
      ext: map['ext']! as String,
    );
    if (!isValidId(info.id) ||
        info.size < 0 ||
        !_hex.hasMatch(info.sha256) ||
        !_ext.hasMatch(info.ext)) {
      throw const DamagedExport('photo list');
    }
    return info;
  });

  /// A photo ID that fits a Photo entry and a file name.
  static bool isValidId(String id) =>
      id.isNotEmpty &&
      id.length <= 255 &&
      RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id);

  @override
  bool operator ==(Object other) =>
      other is PhotoInfo &&
      other.id == id &&
      other.size == size &&
      other.sha256 == sha256 &&
      other.ext == ext;

  @override
  int get hashCode => Object.hash(id, size, sha256, ext);

  @override
  String toString() => 'PhotoInfo(${toJson()})';
}

/// The Data entry (data-model.md, "Data entry").
@immutable
final class ExportData {
  const ExportData({
    required this.records,
    required this.photos,
    required this.missingPhotos,
  });

  /// Places and items; never settings.
  final Snapshot records;
  final List<PhotoInfo> photos;

  /// Live items whose photo file was missing on the exporting phone.
  final int missingPhotos;

  int get liveItems => records.items.values.where((i) => !i.deleted).length;
  int get livePlaces => records.places.values.where((p) => !p.deleted).length;
}

const _magic = [0x57, 0x49, 0x54, 0x58]; // "WITX"
const _dataKind = 1;
const _photoKind = 2;
const _endKind = 3;
const _dataName = 'data';
const _endName = 'end';
const _checkName = 'check';
String _photoName(String id) => 'photo:$id';

/// Writes an export file entry by entry (data-model.md, "Layout"): one
/// photo at most is in memory. The partial-file naming is the exporter's.
final class ExportWriter {
  /// [key] must be the key of [header]'s protection, or null when plain.
  ExportWriter(
    this.target,
    this.header, {
    DataKey? key,
    @visibleForTesting this._checkPhotos = true,
  }) : _key = key {
    if ((key == null) != (header.protection == null) ||
        (key != null && key.id != header.protection!.keyId)) {
      throw ArgumentError('the key must match the header protection');
    }
  }

  final File target;
  final ExportHeader header;
  final DataKey? _key;
  final bool _checkPhotos;

  RandomAccessFile? _file;
  final _hash = _RunningHash();
  List<PhotoInfo>? _listed;
  var _written = 0;
  var _closed = false;

  Future<void> writeData(ExportData data) async {
    if (_listed != null || _closed) throw StateError('data written already');
    final ids = <String>{};
    for (final photo in data.photos) {
      if (!PhotoInfo.isValidId(photo.id) || !ids.add(photo.id)) {
        throw ArgumentError.value(photo.id, 'photo id');
      }
    }
    final file = _file = await target.open(mode: FileMode.writeOnly);
    final headerBytes = Codec.encode(header.toJson()).bytes;
    await _write(file, [..._magic, ExportHeader.currentFormat]);
    await _write(file, _u32(headerBytes.length));
    await _write(file, headerBytes);
    final key = _key;
    final json = {
      'places': [
        for (final id in data.records.places.keys.toList()..sort())
          data.records.places[id]!.toJson(),
      ],
      'items': [
        for (final id in data.records.items.keys.toList()..sort())
          data.records.items[id]!.toJson(),
      ],
      'photos': [for (final p in data.photos) p.toJson()],
      'missingPhotos': data.missingPhotos,
    };
    // Compressing and sealing thousands of records takes a while: off the
    // screen's isolate.
    final body = await _encodeDataApart(json, key);
    await _write(file, [_dataKind, ..._u32(body.length)]);
    await _write(file, body);
    _listed = data.photos;
  }

  /// The next photo of the Data entry's list, with exactly the listed bytes.
  Future<void> writePhoto(String id, Uint8List bytes) async {
    final listed = _listed;
    final file = _file;
    if (listed == null || file == null || _closed) {
      throw StateError('write the data first');
    }
    if (_written >= listed.length || listed[_written].id != id) {
      throw StateError('photo $id is not the next listed');
    }
    final info = listed[_written];
    if (_checkPhotos &&
        (bytes.length != info.size ||
            sha256.convert(bytes).toString() != info.sha256)) {
      throw StateError('photo $id differs from its listing');
    }
    final key = _key;
    final payload = key == null
        ? bytes
        : Seal.seal(bytes, key, SealKind.export, _photoName(id));
    final idBytes = ascii.encode(id);
    await _write(file, [
      _photoKind,
      ..._u32(1 + idBytes.length + payload.length),
      idBytes.length,
      ...idBytes,
    ]);
    await _write(file, payload);
    _written++;
  }

  /// Writes the End entry, flushes and closes.
  Future<void> finish() async {
    final listed = _listed;
    final file = _file;
    if (listed == null || file == null || _closed) {
      throw StateError('write the data first');
    }
    if (_written != listed.length) {
      throw StateError('${listed.length - _written} photos not written');
    }
    final end = utf8.encode(
      jsonEncode({'entries': _written, 'sha256': _hash.close()}),
    );
    final key = _key;
    final body = key == null
        ? end
        : Seal.seal(end, key, SealKind.export, _endName);
    await file.writeFrom([_endKind, ..._u32(body.length), ...body]);
    await file.flush();
    await file.close();
    _closed = true;
  }

  /// Closes and deletes the file. Never throws.
  Future<void> abort() async {
    _closed = true;
    try {
      await _file?.close();
    } on Object {
      // Closed already, or the disk failed: the file goes anyway.
    }
    try {
      await target.delete();
    } on Object {
      // Never created, or gone.
    }
  }

  Future<void> _write(RandomAccessFile file, List<int> bytes) async {
    await file.writeFrom(bytes);
    _hash.add(bytes);
  }

  // A plain function, so that the closure sent to the other isolate holds
  // nothing but its arguments.
  static Future<Uint8List> _encodeDataApart(
    Map<String, Object?> json,
    DataKey? key,
  ) => runApart(() {
    final gzip = Codec.encode(json).bytes;
    return key == null
        ? gzip
        : Seal.seal(gzip, key, SealKind.export, _dataName);
  });
}

/// Reads an export entry by entry; nothing is trusted before it is checked.
final class ExportReader {
  ExportReader._(this._file, this._length);

  final RandomAccessFile _file;
  final int _length;
  late final ExportHeader header;
  final _hash = _RunningHash();
  var _at = 0;
  DataKey? _key;
  List<PhotoInfo>? _listed;
  var _photosRead = false;

  /// Reads the magic, the format and the header. Throws [NotAnExport],
  /// [NewerExport] or [DamagedExport].
  static Future<ExportReader> open(File file) async {
    final raf = await file.open();
    try {
      final reader = ExportReader._(raf, await raf.length());
      if (reader._length < _magic.length) throw const NotAnExport();
      final start = await reader._read(_magic.length, 'magic');
      for (var i = 0; i < _magic.length; i++) {
        if (start[i] != _magic[i]) throw const NotAnExport();
      }
      final format = (await reader._read(1, 'format'))[0];
      if (format > ExportHeader.currentFormat) throw NewerExport(format);
      if (format != ExportHeader.currentFormat) {
        throw const DamagedExport('format');
      }
      final headerLength = _readU32(await reader._read(4, 'header length'));
      final headerBytes = await reader._read(headerLength, 'header');
      final Map<String, Object?> json;
      try {
        json = Codec.decode(headerBytes);
      } on DamagedFile {
        throw const DamagedExport('header');
      }
      reader.header = ExportHeader.fromJson(json);
      return reader;
    } on Object {
      await raf.close();
      rethrow;
    }
  }

  bool get isLocked => header.isProtected && _key == null;

  /// Derives the file key and checks it. Throws [WrongSecret], so the
  /// owner can try again. The passphrase is not kept.
  Future<void> unlock(Passphrase passphrase, Kdf kdf) async {
    final protection = header.protection;
    if (protection == null) return;
    _key = await protection.unlock(passphrase, kdf);
  }

  /// The file key once unlocked, so that a second reading of the same file
  /// needs no passphrase; null for a plain file.
  DataKey? get key => _key;

  /// Unlocks with a key from an earlier reading. Throws [WrongSecret].
  void unlockWithKey(DataKey key) {
    final protection = header.protection;
    if (protection == null) return;
    _key = protection.checked(key);
  }

  /// The Data entry. Throws [DamagedExport].
  Future<ExportData> readData() async {
    if (isLocked) throw StateError('unlock the file first');
    if (_listed != null) throw StateError('data read already');
    final (kind, body) = await _entry();
    if (kind != _dataKind) throw const DamagedExport('no data entry');
    final data = await _decodeDataApart(_open(body, _dataName), header.madeAt);
    _listed = data.photos;
    return data;
  }

  // Thousands of records: decoded off the screen's isolate, by a plain
  // function so that the closure holds nothing but its arguments.
  static Future<ExportData> _decodeDataApart(Uint8List gzip, int madeAt) =>
      runApart(() => _decodeData(gzip, madeAt));

  /// Every Photo entry, checked against the Data entry's list, then the
  /// End entry. Throws [DamagedExport] at the first problem; ends only
  /// when the whole file has been checked.
  Stream<(String id, Uint8List bytes)> photos() async* {
    final listed = _listed;
    if (listed == null) throw StateError('read the data first');
    if (_photosRead) throw StateError('photos read already');
    _photosRead = true;
    for (final info in listed) {
      final (kind, body) = await _entry();
      if (kind != _photoKind) throw const DamagedExport('a photo is missing');
      if (body.isEmpty) throw const DamagedExport('photo entry');
      final idLength = body[0];
      if (body.length < 1 + idLength) throw const DamagedExport('photo id');
      final id = ascii.decode(
        Uint8List.sublistView(body, 1, 1 + idLength),
        allowInvalid: true,
      );
      if (id != info.id) throw const DamagedExport('photo out of order');
      final bytes = _open(
        Uint8List.sublistView(body, 1 + idLength),
        _photoName(id),
      );
      if (bytes.length != info.size ||
          sha256.convert(bytes).toString() != info.sha256) {
        throw const DamagedExport('photo differs from its listing');
      }
      yield (id, Uint8List.fromList(bytes));
    }
    await _end(listed.length);
  }

  Future<void> close() => _file.close();

  Future<void> _end(int photos) async {
    // The hash covers every byte before the End entry.
    final digest = _hash.close();
    final kind = await _read(1, 'end entry', hash: false);
    if (kind[0] != _endKind) throw const DamagedExport('an extra entry');
    final length = _readU32(await _read(4, 'end entry', hash: false));
    final body = await _read(length, 'end entry', hash: false);
    if (_at != _length) throw const DamagedExport('bytes after the end');
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(_open(body, _endName)));
    } on FormatException {
      throw const DamagedExport('end entry');
    }
    if (json is! Map<String, Object?> ||
        json['entries'] != photos ||
        json['sha256'] != digest) {
      throw const DamagedExport('end entry does not match');
    }
  }

  /// The next entry's kind and body.
  Future<(int, Uint8List)> _entry() async {
    final head = await _read(5, 'entry');
    final kind = head[0];
    if (kind != _dataKind && kind != _photoKind && kind != _endKind) {
      throw const DamagedExport('unknown entry');
    }
    if (kind == _endKind) throw const DamagedExport('entry out of place');
    final length = _readU32(Uint8List.sublistView(head, 1));
    return (kind, await _read(length, 'entry body'));
  }

  /// A sealed body opened, or a plain one as it is.
  Uint8List _open(Uint8List body, String name) {
    final key = _key;
    if (key == null) return body;
    try {
      return Seal.open(body, KeyRing.empty.add(key), SealKind.export, name);
    } on DamagedSeal {
      throw DamagedExport('seal of $name');
    } on MissingKey {
      throw DamagedExport('key of $name');
    }
  }

  Future<Uint8List> _read(int count, String what, {bool hash = true}) async {
    if (count > _length - _at) throw DamagedExport('$what cut short');
    final bytes = await _file.read(count);
    if (bytes.length != count) throw DamagedExport('$what cut short');
    _at += count;
    if (hash) _hash.add(bytes);
    return bytes;
  }

  static ExportData _decodeData(Uint8List gzip, int madeAt) {
    final Map<String, Object?> json;
    try {
      json = Codec.decode(gzip);
    } on DamagedFile {
      throw const DamagedExport('data entry');
    }
    return _guard('data entry', () {
      final Snapshot records;
      try {
        records = Snapshot.fromJson({
          'format': Snapshot.currentFormat,
          'device': 'export',
          'writtenAt': madeAt,
          'places': json['places']! as List,
          'items': json['items']! as List,
        });
      } on DamagedFile {
        throw const DamagedExport('records');
      } on NewerFormat {
        throw const DamagedExport('records');
      }
      final photos = [
        for (final p in json['photos']! as List) PhotoInfo.fromJson(p),
      ];
      if ({for (final p in photos) p.id}.length != photos.length) {
        throw const DamagedExport('a photo listed twice');
      }
      final missing = json['missingPhotos']! as int;
      if (missing < 0) throw const DamagedExport('missing photos');
      return ExportData(
        records: records,
        photos: photos,
        missingPhotos: missing,
      );
    });
  }
}

/// Turns missing fields and wrong types into [DamagedExport].
T _guard<T>(String what, T Function() read) {
  try {
    return read();
  } on DamagedExport {
    rethrow;
  } on NewerExport {
    rethrow;
  } on TypeError {
    throw DamagedExport(what);
  } on FormatException {
    throw DamagedExport(what);
  } on ArgumentError {
    throw DamagedExport(what);
  }
}

List<int> _u32(int value) =>
    (ByteData(4)..setUint32(0, value)).buffer.asUint8List();

int _readU32(Uint8List bytes) => ByteData.sublistView(bytes, 0, 4).getUint32(0);

/// SHA-256 of every byte added, computed while streaming.
final class _RunningHash {
  _RunningHash() {
    _input = sha256.startChunkedConversion(_sink);
  }

  final _sink = _DigestSink();
  late final ByteConversionSink _input;
  String? _result;

  void add(List<int> bytes) {
    if (_result != null) throw StateError('hash closed');
    _input.add(bytes);
  }

  /// The hex digest; nothing may be added afterwards.
  String close() {
    if (_result case final result?) return result;
    _input.close();
    return _result = _sink.value.toString();
  }
}

final class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
