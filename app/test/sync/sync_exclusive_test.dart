import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/stamp_clock.dart';
import 'package:whereisthat/sync/sync_engine.dart';

import '../support/fake_account.dart';
import '../support/fakes.dart';
import '../support/test_database.dart';

/// data-model.md, ImportRules.sync.
void main() {
  late AppDatabase db;
  late FakeAccount account;
  late SyncEngine engine;

  setUp(() {
    db = testDatabase();
    addTearDown(db.close);
    account = FakeAccount();
    engine = SyncEngine(
      db: db,
      stamps: StampClock(TickingClock().call),
      account: account,
    );
    addTearDown(engine.dispose);
    // Runs first: lets the sync each exclusive section requests end.
    addTearDown(engine.syncOnce);
  });

  int lists() => account.cloud.calls.where((c) => c == 'list').length;

  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('waits for a running sync', () async {
    await engine.connect();
    final hold = account.cloud.holdList = Completer<void>();
    final sync = engine.syncOnce();
    await settle();
    var started = false;
    final work = engine.exclusive(() async => started = true);
    await settle();
    expect(started, isFalse);
    account.cloud.holdList = null;
    hold.complete();
    await sync;
    await work;
    expect(started, isTrue);
  });

  test('a sync called meanwhile waits for the work to end', () async {
    await engine.connect();
    final release = Completer<void>();
    final work = engine.exclusive(() => release.future);
    await settle();
    final before = lists();
    final sync = engine.syncOnce();
    await settle();
    expect(lists(), before);
    expect(engine.current.syncing, isFalse);
    release.complete();
    await work;
    expect(await sync, SyncResult.done);
    expect(lists(), greaterThan(before));
  });

  test('one sync is requested after the work', () async {
    await engine.connect();
    final before = lists();
    expect(await engine.exclusive(() async => 42), 42);
    await settle();
    expect(lists(), before + 1);
  });

  test('one sync is requested also when the work throws', () async {
    await engine.connect();
    final before = lists();
    await expectLater(
      engine.exclusive<void>(() async => throw StateError('boom')),
      throwsStateError,
    );
    await settle();
    expect(lists(), before + 1);
  });

  test('with no account it simply runs the work', () async {
    expect(await engine.exclusive(() async => 'done'), 'done');
    await settle();
    expect(account.cloud.calls, isEmpty);
  });

  test('two in a row run one after the other', () async {
    final order = <String>[];
    final first = Completer<void>();
    final a = engine.exclusive(() async {
      order.add('a start');
      await first.future;
      order.add('a end');
    });
    final b = engine.exclusive(() async => order.add('b'));
    await settle();
    first.complete();
    await a;
    await b;
    expect(order, ['a start', 'a end', 'b']);
  });
}
