import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:whereisthat/sync/cloud_store.dart';
import 'package:whereisthat/sync/codec.dart';

/// A cloud folder in memory. Records every write and can be told to fail.
class FakeStore implements CloudStore {
  final files = <String, Uint8List>{};

  /// Every blob written, in order: proves that uploads went through the
  /// codec.
  final writes = <(String, CompressedBlob)>[];

  /// Calls made, such as `list`, `read:name`, `write:name`.
  final calls = <String>[];

  /// The next call of each kind fails with this, then the failure is
  /// cleared. Keys: `list`, `read`, `write`, `delete`.
  final failNext = <String, CloudFailureKind>{};

  /// When set, the next write fails and leaves the stored file as it was,
  /// as Drive does when an upload is cut.
  bool cutNextWrite = false;

  /// Files returned with damaged bytes, while kept intact in [files].
  final damaged = <String>{};

  void _maybeFail(String kind) {
    final failure = failNext.remove(kind);
    if (failure != null) throw CloudFailure(failure, 'scripted');
  }

  @override
  Future<List<CloudFile>> list() async {
    calls.add('list');
    _maybeFail('list');
    return [
      for (final MapEntry(:key, :value) in files.entries)
        CloudFile(
          name: key,
          checksum: md5.convert(value).toString(),
          size: value.length,
        ),
    ];
  }

  @override
  Future<Uint8List> read(String name) async {
    calls.add('read:$name');
    _maybeFail('read');
    final bytes = files[name];
    if (bytes == null) throw CloudFailure(CloudFailureKind.unknown, 'no $name');
    if (damaged.contains(name)) {
      return Uint8List.fromList([...bytes.take(bytes.length ~/ 2), 1, 2, 3]);
    }
    return bytes;
  }

  @override
  Future<void> write(String name, CompressedBlob blob) async {
    calls.add('write:$name');
    _maybeFail('write');
    if (cutNextWrite) {
      cutNextWrite = false;
      throw const CloudFailure(CloudFailureKind.offline, 'cut');
    }
    files[name] = blob.bytes;
    writes.add((name, blob));
  }

  @override
  Future<void> delete(String name) async {
    calls.add('delete:$name');
    _maybeFail('delete');
    files.remove(name);
  }

  int get storeCalls => calls.length;
}
