import 'dart:async';
import 'dart:io';

import 'package:whereisthat/backup/export_format.dart';
import 'package:whereisthat/backup/exporter.dart';
import 'package:whereisthat/backup/importer.dart';
import 'package:whereisthat/crypto/key_envelope.dart' show WrongSecret;
import 'package:whereisthat/crypto/secret.dart';
import 'package:whereisthat/sync/snapshot.dart';

/// Records of [items] live items and [places] live places.
Snapshot fakeRecords({int items = 0, int places = 0}) => Snapshot(
  device: 'export',
  writtenAt: 0,
  places: {
    for (var i = 0; i < places; i++)
      'p$i': PlaceRecord(
        id: 'p$i',
        name: 'Place $i',
        nameAt: 1,
        parent: null,
        parentAt: 1,
        deleted: false,
        deletedAt: 1,
        lastUsedAt: 1,
      ),
  },
  items: {
    for (var i = 0; i < items; i++)
      'i$i': ItemRecord(
        id: 'i$i',
        createdAt: 1,
        name: 'Imported $i',
        nameAt: 1,
        placeAt: 1,
        deleted: false,
        deletedAt: 1,
      ),
  },
);

/// An exporter for widget tests: no file is ever touched.
class FakeExporter implements Exporter {
  int items = 3;
  int places = 2;
  int photos = 4;
  int missing = 0;

  /// Bytes per photo in the estimate, by choice.
  final sizes = {
    PhotoChoice.compressed: 300 << 10,
    PhotoChoice.original: 5 << 20,
  };

  /// While set, [run] waits for it after its first progress report.
  Completer<void>? hold;

  /// When set, [run] throws it.
  Object? failure;

  final runs = <({PhotoChoice choice, String? passphrase})>[];
  final plans = <PhotoChoice>[];

  @override
  Future<ExportPlan> plan(PhotoChoice choice) async {
    plans.add(choice);
    return ExportPlan(
      choice: choice,
      records: fakeRecords(items: items, places: places),
      photos: [
        for (var i = 0; i < photos; i++)
          (photoId: 'ph$i', file: File('/memory/ph$i.jpg'), isCopy: false),
      ],
      missingPhotos: missing,
      estimatedBytes: photos * sizes[choice]! + 1000,
    );
  }

  @override
  Future<File> run(
    ExportPlan plan, {
    String? passphrase,
    void Function(int done, int total)? progress,
    CancelToken? cancel,
  }) async {
    runs.add((choice: plan.choice, passphrase: passphrase));
    progress?.call(1, 4);
    final wait = hold;
    if (wait != null) {
      await wait.future;
      if (cancel?.cancelled ?? false) throw const ExportCancelled();
    }
    final error = failure;
    if (error != null) throw error;
    progress?.call(4, 4);
    return File('/memory/exports/where-is-that-2026-12-30.wit');
  }
}

/// An importer for widget tests: [read] and [apply] answer as told.
class FakeImporter implements Importer {
  /// What the picked file is; [read] returns it or throws [readFailure].
  ExportHeader header = ExportHeader(
    format: 1,
    madeAt: DateTime.utc(2026, 12, 30, 10).millisecondsSinceEpoch,
    appVersion: exportAppVersion,
    photos: PhotoChoice.compressed,
  );
  int items = 5;
  int places = 2;
  int photos = 3;
  int onBoth = 0;
  bool phoneHasData = false;
  Object? readFailure;

  /// For a protected file: the passphrase that opens it.
  String? passphrase;

  /// Runs when [apply] is called, such as adding the items to the phone.
  Future<void> Function()? onApply;
  Object? applyFailure;
  Completer<void>? hold;
  ImportResult result = const ImportResult(added: 7, changed: 0);

  final reads = <String?>[];
  int applies = 0;
  final discarded = <File>[];

  @override
  Future<ImportPlan> read(File file, {Passphrase? passphrase}) async {
    reads.add(passphrase?.text);
    final failure = readFailure;
    if (failure != null) throw failure;
    final locked = this.passphrase != null && passphrase == null;
    if (passphrase != null && passphrase.text != this.passphrase) {
      throw const WrongSecret();
    }
    return ImportPlan(
      file: file,
      header: header,
      data: locked
          ? null
          : ExportData(
              records: fakeRecords(items: items, places: places),
              photos: [
                for (var i = 0; i < photos; i++)
                  PhotoInfo(id: 'ph$i', size: 1, sha256: '0' * 64, ext: '.jpg'),
              ],
              missingPhotos: 0,
            ),
      onBoth: onBoth,
      phoneHasData: phoneHasData,
    );
  }

  @override
  Future<ImportResult> apply(
    ImportPlan plan, {
    void Function(int done, int total)? progress,
  }) async {
    applies++;
    progress?.call(1, 3);
    await hold?.future;
    final failure = applyFailure;
    if (failure != null) throw failure;
    await onApply?.call();
    progress?.call(3, 3);
    return result;
  }

  @override
  Future<void> discard(File file) async => discarded.add(file);
}
