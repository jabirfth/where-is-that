import 'package:whereisthat/data/database.dart';
import 'package:whereisthat/data/item_repository.dart';
import 'package:whereisthat/data/local_settings.dart';
import 'package:whereisthat/data/place_repository.dart';
import 'package:whereisthat/data/shared_settings.dart';
import 'package:whereisthat/data/stamp_clock.dart';
import 'package:whereisthat/sync/sync_engine.dart';
import 'package:whereisthat/sync/sync_state.dart';

import 'fake_account.dart';
import 'fake_store.dart';
import 'fakes.dart';
import 'test_database.dart';

/// One simulated phone: its own database and clock, sharing [cloud] with
/// the others. Call [close] when done.
class Phone {
  Phone(FakeStore cloud, {DateTime? start})
    : db = testDatabase(),
      photos = MemoryPhotoStore() {
    final clock = TickingClock(start);
    stamps = StampClock(clock.call);
    account = FakeAccount(store: cloud);
    items = ItemRepository(db, photos, stamps: stamps);
    places = PlaceRepository(db, stamps: stamps);
    engine = SyncEngine(db: db, stamps: stamps, account: account);
    settings = LocalSettingsStore(db);
    shared = SharedSettingsStore(db, stamps);
  }

  final AppDatabase db;
  final MemoryPhotoStore photos;
  late final StampClock stamps;
  late final FakeAccount account;
  late final ItemRepository items;
  late final PlaceRepository places;
  late final SyncEngine engine;
  late final LocalSettingsStore settings;
  late final SharedSettingsStore shared;

  /// Everything the owner can see or that sync carries, without the
  /// device-only parts.
  Future<Object> visibleState() async {
    final snapshot = await SyncState(db, stamps).export('any');
    final live = await items.watchRecent().first;
    return {
      'places': snapshot.places,
      'items': {
        for (final MapEntry(:key, :value) in snapshot.items.entries)
          key: value.isPurged || value.deleted ? 'deleted' : value,
      },
      'paths': {for (final i in live) i.id: i.placePath},
    };
  }

  Future<void> close() async {
    engine.dispose();
    await db.close();
  }
}
