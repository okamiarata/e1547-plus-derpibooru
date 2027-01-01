import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// §1386: followed MangaDex pool died in FollowSync
/// after restart ("pool is not loaded yet") because the
/// synthetic-id -> manga UUID ref lived only in memory;
/// title-search posts also counted leftover.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pool ref persists and rehydrates after restart', () async {
    SharedPreferences.setMockInitialValues({});
    debugResetMangaDexRefs();
    final int poolId = mangaDexPoolId('manga-uuid-1', 'es');
    registerMangaDexRef(
      poolId,
      const MangaDexRef(
        kind: 'pool',
        id: 'manga-uuid-1',
        mangaId: 'manga-uuid-1',
        language: 'es',
        name: 'Obra',
      ),
    );
    // Debounced persist.
    await Future<void>.delayed(const Duration(milliseconds: 700));
    // Simulate restart: memory gone, prefs remain.
    debugResetMangaDexRefs();
    expect(mangaDexRefForId(poolId), isNull);
    await hydrateMangaDexRefs();
    final MangaDexRef? ref = mangaDexRefForId(poolId);
    expect(ref?.mangaId, 'manga-uuid-1');
    expect(ref?.language, 'es');
  });

  test('sync/search/pool hydrate and byTags stamps MangaDex', () {
    final String sync = File('lib/follow/data/sync.dart').readAsStringSync();
    expect(sync, contains('await hydrateMangaDexRefs();'));
    // §1377 skip-one-multiple already prevents Sync failed.
    expect(sync, contains('Sync follow skipped'));
    final String client =
        File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('await hydrateMangaDexRefs();'));
    expect(
      client,
      contains('allowTagged: _isPhilomena || _isPixiv || _isMangaDex'),
    );
    final String pool = File('lib/pool/data/client.dart').readAsStringSync();
    expect(pool, contains('await hydrateMangaDexRefs();'));
  });
}
