import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/posts.dart';

/// §227 Gallery Favourites: liked posts of every Gallery
/// source merged newest first; each signed-in identity is
/// asked for `fav:<username>`, anonymous identities are
/// skipped and one dead source does not hide the others.
void main() {
  late AppDatabase sqlite;
  late IdentityRepository identities;
  final List<String> asked = [];

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
  });

  setUp(() async {
    sqlite = AppDatabase(NativeDatabase.memory());
    identities = IdentityRepository(sqlite);
    asked.clear();
    await identities.add(
      const IdentityRequest(host: 'https://derpibooru.org', username: 'okami'),
    );
    await identities.add(
      const IdentityRequest(host: 'https://e621.net', username: 'okami'),
    );
    // Anonymous: no favourites to ask for.
    await identities.add(const IdentityRequest(host: 'https://blep.art'));
  });

  tearDown(() => sqlite.close());

  Future<NewSubmissionsSource> source() async {
    return NewSubmissionsSource(
      storage: AppStorage(
        preferences: await SharedPreferences.getInstance(),
        temporaryFiles: '.',
        queryCache: CachedQuery.asNewInstance(),
        sqlite: sqlite,
      ),
      subscriptions: TagSubscriptionRepository(database: sqlite),
      identities: identities,
      fetcher:
          ({
            required Identity identity,
            required List<String> tags,
            required int page,
          }) async {
            asked.add('${identity.host} ${tags.join(' ')} p$page');
            if (identity.host.contains('e621')) {
              throw Exception('boom');
            }
            return [
              samplePost(id: 2).copyWith(createdAt: DateTime.utc(2026, 12, 3)),
              samplePost().copyWith(createdAt: DateTime.utc(2026, 12, 5)),
            ];
          },
    );
  }

  test(
    'asks fav:<username> per signed-in source, merges, errors honest',
    () async {
      final NewSubmissionsSource src = await source();
      expect(await src.hasFavouriteAccounts(), isTrue);
      final NewSubmissionsLoad load = await src.fetchFavouritesPage(1);
      expect(asked, contains('https://derpibooru.org fav:okami p1'));
      expect(asked, contains('https://e621.net fav:okami p1'));
      expect(asked.any((a) => a.contains('blep')), isFalse);
      expect(load.posts.map((p) => p.post.id).toList(), [1, 2]);
      expect(load.errors.keys, ['e621.net']);
    },
  );
}
