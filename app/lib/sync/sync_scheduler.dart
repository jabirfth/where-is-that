import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/widgets.dart';

import '../data/database.dart';
import 'sync_engine.dart';

/// Decides when sync runs, while the app is open: at start, when the app
/// comes back, shortly after changes, and on request (FR-007, FR-014).
class SyncScheduler {
  SyncScheduler({
    required this._sync,
    required this._connected,
    required this._lastDeletionAt,
    this._now = DateTime.now,
  });

  /// Quiet time after the last change before a sync.
  static const quiet = Duration(seconds: 60);

  /// Longest wait after the first change while edits continue.
  static const longest = Duration(minutes: 5);

  /// Undo time after a deletion (5 s), with a margin: an undone deletion
  /// never leaves the phone (FR-013).
  static const undoWait = Duration(seconds: 6);

  final Future<SyncResult> Function() _sync;
  final Future<bool> Function() _connected;

  /// Stamp of the most recent deletion still within its undo time, if any.
  final Future<int?> Function() _lastDeletionAt;
  final DateTime Function() _now;

  Timer? _timer;
  DateTime? _firstChange;
  bool _disposed = false;
  final _subscriptions = <StreamSubscription<Object?>>[];
  AppLifecycleListener? _lifecycle;

  /// Watches [db] for changes and the app for coming back to the screen.
  void attach(AppDatabase db) {
    _subscriptions.add(
      db
          .tableUpdates(
            TableUpdateQuery.onAllTables([
              db.items,
              db.places,
              db.sharedSettings,
            ]),
          )
          .listen((_) => onChanged()),
    );
    _lifecycle = AppLifecycleListener(onResume: onResumed);
  }

  void onStart() => unawaited(syncNow());

  void onResumed() => unawaited(syncNow());

  void onChanged() {
    if (_disposed) return;
    final now = _now();
    final first = _firstChange ??= now;
    final due = [
      now.add(quiet),
      first.add(longest),
    ].reduce((a, b) => a.isBefore(b) ? a : b);
    _timer?.cancel();
    _timer = Timer(due.difference(now), () => unawaited(syncNow()));
  }

  /// Runs a sync now, or as soon as the undo time of a recent deletion is
  /// over. Does nothing when not connected.
  Future<void> syncNow() async {
    if (_disposed) return;
    _timer?.cancel();
    _timer = null;
    _firstChange = null;
    if (!await _connected()) return;
    final deletion = await _lastDeletionAt();
    if (deletion != null) {
      final wait = DateTime.fromMillisecondsSinceEpoch(
        deletion,
        isUtc: true,
      ).add(undoWait).difference(_now());
      if (wait > Duration.zero) {
        // Never more than the undo time: a stamp from a phone whose clock
        // is ahead must not hold sync back.
        final capped = math.min(wait.inMilliseconds, undoWait.inMilliseconds);
        _timer = Timer(
          Duration(milliseconds: math.max(capped, 1)),
          _syncAfterUndo,
        );
        return;
      }
    }
    if (_disposed) return;
    await _sync();
  }

  void _syncAfterUndo() {
    if (_disposed) return;
    _timer = null;
    unawaited(_sync());
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    _lifecycle?.dispose();
  }
}
