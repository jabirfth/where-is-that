import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/widgets.dart';

import '../data/database.dart';
import 'sync_engine.dart';

/// Decides when sync runs, while the app is open: at start, when the app
/// comes back, shortly after changes, every [tick] while on screen, and on
/// request (FR-007, FR-014).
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

  /// While the app is on screen, a sync this often brings in what other
  /// phones sent, such as a new photo (specs/005-photo-sync, SC-004).
  static const tick = Duration(seconds: 30);

  final Future<SyncResult> Function() _sync;
  final Future<bool> Function() _connected;

  /// Stamp of the most recent deletion still within its undo time, if any.
  final Future<int?> Function() _lastDeletionAt;
  final DateTime Function() _now;

  Timer? _timer;
  Timer? _ticker;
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
    _lifecycle = AppLifecycleListener(
      onResume: onResumed,
      onHide: onPaused,
      onPause: onPaused,
    );
  }

  void onStart() {
    _startTicking();
    unawaited(syncNow());
  }

  void onResumed() {
    _startTicking();
    unawaited(syncNow());
  }

  /// The app left the screen: no more ticks until it comes back. A pending
  /// change syncs now, since Android may freeze the app while it is away
  /// and the owner may uninstall it.
  void onPaused() {
    _ticker?.cancel();
    _ticker = null;
    if (_firstChange != null) unawaited(syncNow());
  }

  void _startTicking() {
    if (_disposed) return;
    _ticker?.cancel();
    _ticker = Timer.periodic(tick, (_) {
      // A pending change syncs after its own quiet time.
      if (_firstChange == null) unawaited(syncNow());
    });
  }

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
    _ticker?.cancel();
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    _lifecycle?.dispose();
  }
}
