import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:whereisthat/sync/sync_engine.dart';
import 'package:whereisthat/sync/sync_scheduler.dart';

/// When sync runs by itself (User Story 5, FR-007, FR-013, SC-006).
void main() {
  late List<Duration> syncs;
  late bool connected;
  late int? lastDeletion;
  late FakeAsync clock;
  late SyncScheduler scheduler;
  final start = DateTime.utc(2026, 12, 24, 10);

  DateTime now() => start.add(clock.elapsed);

  void setUpScheduler(FakeAsync async) {
    clock = async;
    syncs = [];
    connected = true;
    lastDeletion = null;
    scheduler = SyncScheduler(
      sync: () async {
        syncs.add(async.elapsed);
        return SyncResult.done;
      },
      connected: () async => connected,
      lastDeletionAt: () async => lastDeletion,
      now: now,
    );
  }

  test('runs when the app starts and when it comes back', () {
    fakeAsync((async) {
      setUpScheduler(async);
      scheduler.onStart();
      async.flushMicrotasks();
      expect(syncs, [Duration.zero]);
      scheduler.onPaused(); // No ticks while away.
      async.elapse(const Duration(minutes: 1));
      scheduler.onResumed();
      async.flushMicrotasks();
      expect(syncs, hasLength(2));
      scheduler.dispose();
    });
  });

  test('runs 60 s after the last change', () {
    fakeAsync((async) {
      setUpScheduler(async);
      scheduler.onChanged();
      async.elapse(const Duration(seconds: 30));
      scheduler.onChanged();
      async.elapse(const Duration(seconds: 59));
      expect(syncs, isEmpty);
      async.elapse(const Duration(seconds: 2));
      expect(syncs, [const Duration(seconds: 90)]);
      scheduler.dispose();
    });
  });

  test('while edits continue, runs at most 5 minutes after the first one', () {
    fakeAsync((async) {
      setUpScheduler(async);
      // 20 edits a minute for 7 minutes.
      for (var i = 0; i < 140; i++) {
        scheduler.onChanged();
        async.elapse(const Duration(seconds: 3));
      }
      async.elapse(const Duration(minutes: 2));
      expect(syncs.first, lessThanOrEqualTo(const Duration(minutes: 5)));
      expect(syncs, hasLength(lessThanOrEqualTo(3)));
      scheduler.dispose();
    });
  });

  test('20 edits in one minute give at most 2 syncs', () {
    fakeAsync((async) {
      setUpScheduler(async);
      for (var i = 0; i < 20; i++) {
        scheduler.onChanged();
        async.elapse(const Duration(seconds: 3));
      }
      async.elapse(const Duration(minutes: 10));
      expect(syncs, hasLength(lessThanOrEqualTo(2)));
      scheduler.dispose();
    });
  });

  test('a pending change syncs as soon as the app leaves the screen', () {
    // Android may freeze the app once it is away, and the owner may
    // uninstall it: the change must not wait for its quiet time.
    fakeAsync((async) {
      setUpScheduler(async);
      scheduler.onChanged();
      async.elapse(const Duration(seconds: 10));
      scheduler.onPaused();
      async.flushMicrotasks();
      expect(syncs, [const Duration(seconds: 10)]);
      async.elapse(const Duration(minutes: 10));
      expect(syncs, hasLength(1));
      scheduler.dispose();
    });
  });

  test('leaving the screen with nothing pending does not sync', () {
    fakeAsync((async) {
      setUpScheduler(async);
      scheduler.onPaused();
      async.elapse(const Duration(minutes: 1));
      expect(syncs, isEmpty);
      scheduler.dispose();
    });
  });

  test('waits until the undo time of a deletion is over', () {
    fakeAsync((async) {
      setUpScheduler(async);
      lastDeletion = now().millisecondsSinceEpoch;
      scheduler.syncNow();
      async.flushMicrotasks();
      expect(syncs, isEmpty);
      async.elapse(const Duration(seconds: 5));
      expect(syncs, isEmpty);
      async.elapse(const Duration(seconds: 2));
      expect(syncs, hasLength(1));
      expect(syncs.single, greaterThanOrEqualTo(const Duration(seconds: 6)));
      scheduler.dispose();
    });
  });

  test('a deletion stamped ahead by another phone holds sync back no more '
      'than the undo time', () {
    fakeAsync((async) {
      setUpScheduler(async);
      lastDeletion = now().add(const Duration(days: 2)).millisecondsSinceEpoch;
      scheduler.syncNow();
      async.elapse(const Duration(seconds: 7));
      expect(syncs, hasLength(1));
      scheduler.dispose();
    });
  });

  test('does nothing when not connected', () {
    fakeAsync((async) {
      setUpScheduler(async);
      connected = false;
      scheduler.onStart();
      scheduler.onChanged();
      async.elapse(const Duration(minutes: 10));
      expect(syncs, isEmpty);
      scheduler.dispose();
    });
  });

  test('stops after dispose', () {
    fakeAsync((async) {
      setUpScheduler(async);
      scheduler.onChanged();
      scheduler.dispose();
      async.elapse(const Duration(minutes: 10));
      expect(syncs, isEmpty);
    });
  });

  group('30 s tick while on screen (specs/005-photo-sync, SC-004)', () {
    test('syncs every 30 s after start, and stops when the app leaves', () {
      fakeAsync((async) {
        setUpScheduler(async);
        scheduler.onStart();
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 95));
        expect(syncs, [
          Duration.zero,
          const Duration(seconds: 30),
          const Duration(seconds: 60),
          const Duration(seconds: 90),
        ]);
        scheduler.onPaused();
        async.elapse(const Duration(minutes: 5));
        expect(syncs, hasLength(4));

        scheduler.onResumed();
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 31));
        expect(syncs, hasLength(6));
        scheduler.dispose();
      });
    });

    test('does nothing when not connected', () {
      fakeAsync((async) {
        setUpScheduler(async);
        connected = false;
        scheduler.onStart();
        async.elapse(const Duration(minutes: 2));
        expect(syncs, isEmpty);
        scheduler.dispose();
      });
    });

    test('leaves a pending change to its own quiet time', () {
      fakeAsync((async) {
        setUpScheduler(async);
        scheduler.onStart();
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 20));
        scheduler.onChanged(); // Due at 80 s.
        async.elapse(const Duration(seconds: 61));
        // The ticks at 30 s and 60 s were skipped; the change synced at 80 s.
        expect(syncs, [Duration.zero, const Duration(seconds: 80)]);
        scheduler.dispose();
      });
    });

    test('stops on dispose', () {
      fakeAsync((async) {
        setUpScheduler(async);
        scheduler.onStart();
        async.flushMicrotasks();
        scheduler.dispose();
        async.elapse(const Duration(minutes: 2));
        expect(syncs, [Duration.zero]);
      });
    });
  });
}
