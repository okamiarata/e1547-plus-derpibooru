import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/posts.dart';

/// §235 read-only sources never join Gallery Favourites (no
/// "favorites are not read in the app" error cards), and §236
/// a session-expired error is recognized so its card can offer
/// a Sign in button.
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
    // Read-only Custom Hosts from Okami's screenshot, plus
    // read-only presets: none may be asked for favourites.
    for (final String host in [
      'https://artistalley.org',
      'https://commissions.gg',
      'https://ych.commishes.com',
      'https://rule34.xxx',
    ]) {
      await identities.add(IdentityRequest(host: host, username: 'okami'));
    }
  });

  tearDown(() => sqlite.close());

  test('§235 read-only hosts are excluded from favourites', () async {
    expect(galleryFavouritesIncludesHost('https://derpibooru.org'), isTrue);
    expect(galleryFavouritesIncludesHost('https://e621.net'), isTrue);
    expect(galleryFavouritesIncludesHost('https://tailspace.com'), isTrue);
    expect(galleryFavouritesIncludesHost('https://artistalley.org'), isFalse);
    expect(galleryFavouritesIncludesHost('https://commissions.gg'), isFalse);
    expect(galleryFavouritesIncludesHost('https://ych.commishes.com'), isFalse);
    // §335/§355: Inkbunny favourites are real now.
    expect(galleryFavouritesIncludesHost('https://inkbunny.net'), isTrue);
    expect(galleryFavouritesIncludesHost('https://rule34.xxx'), isFalse);

    final NewSubmissionsSource src = NewSubmissionsSource(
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
            asked.add(identity.host);
            return [samplePost()];
          },
    );
    final NewSubmissionsLoad load = await src.fetchFavouritesPage(1);
    expect(asked, ['https://derpibooru.org']);
    expect(load.errors, isEmpty);
    expect(load.posts, hasLength(1));
    // §236: the error host resolves back to its saved identity.
    final Identity? identity = await src.identityForErrorHost('derpibooru.org');
    expect(identity?.username, 'okami');
  });

  test('§236 session errors ask for sign-in, others do not', () {
    expect(
      sessionErrorNeedsSignIn(
        'Unsupported operation: Your DeviantArt session expired. '
        'Sign in again in Edit account; guest browsing (RSS) '
        'still works.',
      ),
      isTrue,
    );
    expect(sessionErrorNeedsSignIn('Not signed in on this source'), isTrue);
    expect(sessionErrorNeedsSignIn('Took too long to answer.'), isFalse);
    expect(
      sessionErrorNeedsSignIn(
        'Artist Alley favorites are not read in the app; this '
        'Custom Host source is read-only.',
      ),
      isFalse,
    );
  });
}
