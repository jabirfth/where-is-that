import 'dart:math' as math;

import 'database.dart';

/// Hybrid clock for change stamps: milliseconds since epoch, UTC, but
/// always past every stamp given or seen before.
///
/// A change made after receiving another phone's change therefore wins,
/// even when this phone's clock is behind. See
/// specs/004-cloud-sync/research.md.
class StampClock {
  StampClock(this._now);

  final DateTime Function() _now;
  int _last = 0;

  /// A new stamp, strictly greater than any before.
  int next() {
    final wall = _now().toUtc().millisecondsSinceEpoch;
    _last = math.max(wall, _last + 1);
    return _last;
  }

  /// Records a stamp received from elsewhere, so later stamps exceed it.
  void observe(int stamp) {
    if (stamp > _last) _last = stamp;
  }

  /// Observes the highest stamp already stored.
  Future<void> seedFrom(AppDatabase db) async {
    final row = await db
        .customSelect(
          'SELECT max(coalesce((SELECT max(updated_at) FROM places), 0), '
          'coalesce((SELECT max(updated_at) FROM items), 0)) AS top',
        )
        .getSingle();
    observe(row.read<int>('top'));
  }
}
