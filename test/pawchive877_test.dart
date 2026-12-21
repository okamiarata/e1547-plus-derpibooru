import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §877 Pawchive favourites from Okami's HAR
/// 2026-12-21 (`/favorites` creators + posts).
/// Fixtures are synthetic; no HAR values copied.
void main() {
  const String creatorsHtml = '''
<a class="user-card " href="/patreon/user/222" data-id="222"
   data-service="patreon" data-style="background-image:url(/banners/patreon/222)">
  <div class="user-card__info">
    <div class="user-card__name">Synthetic Creator</div>
    <div class="user-card__service">Patreon</div>
    <div class="user-card__updated"><time datetime="2026-12-21 10:00:00">x</time></div>
  </div>
</a>
<a class="user-card " href="/fanbox/user/333" data-id="333" data-service="fanbox">
  <div class="user-card__name">Second</div>
</a>
''';
  const String postsHtml = '''
<article class="post-card post-card--preview" data-id="111"
  data-service="patreon" data-user="222">
  <a href="/patreon/user/222/post/111">
    <img class="post-card__image" src="https://img.pawchive.pw/thumbnail/data/aa/bb.jpg">
    <header class="post-card__header">Synthetic Favourite</header>
    <time datetime="2026-12-20 09:00:00">x</time>
  </a>
</article>
''';

  test('favourite creators parse from /favorites cards', () {
    final creators = pawchiveFavoriteCreatorsFromHtml(creatorsHtml);
    expect(creators, hasLength(2));
    expect(creators.first.name, 'Synthetic Creator');
    expect(creators.first.key, 'patreon:222');
    expect(creators.first.queryToken, 'creator:patreon:222');
    expect(creators.first.updated, isNotNull);
    expect(creators.last.service, 'fanbox');
  });

  test('favourite posts parse and mark favourited', () {
    final cards = pawchiveCardsFromHtml(postsHtml);
    expect(cards, hasLength(1));
    expect(cards.single.ref.key, 'patreon/222/111');
    final post = pawchivePostFromCard(
      cards.single,
      creatorName: 'Synthetic Creator',
      isFavorited: true,
    );
    expect(post.isFavorited, isTrue);
    expect(post.uploaderName, 'Synthetic Creator');
    expect(post.description, 'Synthetic Favourite');
  });

  test('pawchive:feed is Post Updates, Follows listing', () {
    expect(pawchiveParseQuery('pawchive:feed').feed, isTrue);
    final section = followedSectionForHost('https://pawchive.pw');
    expect(section.kind, FollowedSectionKind.listing);
    expect(section.tags, 'pawchive:feed');
  });

  test('client reads web /favorites, guessed API route gone', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains("'\$pawchiveBaseUrl/favorites'"));
    expect(client, contains("'type': 'artist', 'sort': 'updated'"));
    expect(client, contains("'type': 'post', 'sort': 'faved_seq'"));
    expect(client, isNot(contains("'/api/v1/account/favorites'")));
    expect(client, contains('_pawchiveWarmFavorites'));
    final String navigation = File(
      'lib/app/data/navigation.dart',
    ).readAsStringSync();
    expect(navigation, contains('PawchiveArtistsPage(favoritesOnly: true)'));
  });
}
