import 'package:e1547/app/app.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';
import '../_support/posts.dart';

/// §552/§553 Multimedia New Submissions: Music asks only
/// music-capable sources with their server type query
/// (Derpibooru/e621 never error on Music, SoFurry/Inkbunny
/// music loads), Video asks every video source with its
/// type query, and GIF/ugoira count as Video.
void main() {
  test('§552 media queries by capability', () {
    expect(
      multimediaMediaQueries('https://derpibooru.org').map((m) => m.query),
      ['animated:true'],
    );
    expect(multimediaMediaQueries('https://e621.net').map((m) => m.query), [
      'filetype:webm',
    ]);
    expect(
      multimediaMediaQueries('https://www.sofurry.com').map((m) => m.query),
      ['category:music', 'category:video'],
    );
    expect(multimediaMediaQueries('https://inkbunny.net').map((m) => m.query), [
      'type:music',
      'type:video',
    ]);
    expect(
      multimediaMediaQueries(
        'https://www.sofurry.com',
        musicOnly: true,
      ).map((m) => m.query),
      ['category:music'],
    );
  });

  test('§553 gif and ugoira are Video in Multimedia', () {
    expect(
      multimediaGalleryPostVisible(
        samplePost(ext: 'gif', file: 'https://derpicdn.net/a.gif'),
        music: false,
        hideNsfw: false,
        host: 'https://derpibooru.org',
      ),
      isTrue,
    );
    expect(
      multimediaGalleryPostVisible(
        samplePost(ext: 'ugoira'),
        music: false,
        hideNsfw: false,
        host: 'https://www.pixiv.net',
      ),
      isTrue,
    );
    expect(
      multimediaGalleryPostVisible(
        samplePost(ext: 'mp3'),
        music: true,
        hideNsfw: false,
        host: 'https://inkbunny.net',
      ),
      isTrue,
    );
  });

  late TestEnvironment env;
  late AppStorage storage;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
  });

  tearDownAll(() => env.dispose());

  test('§552 fetchPage asks each source only its media', () async {
    final IdentityRepository identities = IdentityRepository(env.sqlite);
    final List<Identity> accounts = [];
    for (final String host in [
      'https://derpibooru.org',
      'https://e621.net',
      'https://www.sofurry.com',
      'https://inkbunny.net',
    ]) {
      final Identity identity = await identities.add(
        IdentityRequest(host: host, username: 'tester'),
      );
      accounts.add(identity);
      await FollowRepository(
        database: env.sqlite,
      ).add(const FollowRequest(tags: 'wolf'), identity.id);
    }
    final List<String> asks = [];
    final NewSubmissionsSource source = NewSubmissionsSource(
      storage: storage,
      subscriptions: TagSubscriptionRepository(database: env.sqlite),
      identities: identities,
      fetcher: ({required identity, required tags, required page}) async {
        asks.add('${identity.host} ${tags.join(',')}');
        if (tags.join(' ').contains('music')) {
          return [samplePost(id: 1, ext: 'mp3')];
        }
        return [samplePost(id: 2, ext: 'gif')];
      },
    );
    final NewSubmissionsLoad load = await source.fetchPage(
      1,
      multimediaMedia: true,
    );
    expect(load.errors, isEmpty);
    expect(asks.where((ask) => ask.contains('derpibooru')), [
      'https://derpibooru.org wolf animated:true',
    ]);
    expect(asks.where((ask) => ask.contains('e621')), [
      'https://e621.net wolf filetype:webm',
    ]);
    expect(asks.where((ask) => ask.contains('sofurry')), [
      'https://www.sofurry.com wolf category:music',
      'https://www.sofurry.com wolf category:video',
    ]);
    expect(asks.where((ask) => ask.contains('inkbunny')), [
      'https://inkbunny.net wolf type:music',
      'https://inkbunny.net wolf type:video',
    ]);
    // Music posts from SoFurry/Inkbunny, video (gif) from all.
    expect(load.posts.where((item) => item.post.ext == 'mp3').length, 2);
    expect(load.posts.where((item) => item.post.ext == 'gif').length, 4);
  });
}
