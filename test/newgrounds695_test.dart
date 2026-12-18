import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/identity/data/presets.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/feed_client.dart';
import 'package:e1547/studio/data/feed_parser.dart';
import 'package:e1547/studio/data/feed_recommendations.dart';
import 'package:e1547/studio/data/newgrounds_feed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §695 (Okami 2026-12-18): the Newgrounds user/social
/// feed (newgrounds.com/social) in Feeds, like SoFurry/
/// FurAffinity — virtual subscription, saved website
/// session, no API key, honest sign-in error without one.
const String _socialHtml = '''
<html><body>
<div class="feed-item">
  <a href="https://artistone.newgrounds.com"><img src="https://uimg.ngfiles.com/icons/avatar-artistone.png"></a>
  <a href="/portal/view/987654"><img src="https://picon.ngfiles.com/987000/flash_987654.png" alt="Cool Movie"></a>
  <time datetime="2026-12-18T10:00:00Z"></time>
</div>
<div class="feed-item">
  <a href="https://www.newgrounds.com/art/view/artisttwo/sunset-study">Sunset Study</a>
  <img data-src="//art.ngfiles.com/images/1234/1234_artisttwo_sunset.jpg">
  <a href="https://artisttwo.newgrounds.com/">artisttwo</a>
</div>
<div class="feed-item">
  <a href="/audio/listen/555001">Chiptune Loop</a>
  <a href="https://artistthree.newgrounds.com">artistthree</a>
  <span>Adult</span>
</div>
<div class="feed-item">
  <a href="/portal/view/987654">Cool Movie again</a>
</div>
<a href="https://www.newgrounds.com/social">Social</a>
<a href="https://example.com/portal/view/1">Not Newgrounds</a>
</body></html>
''';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.body, {this.status = 200});

  final String body;
  final int status;
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    last = options;
    return ResponseBody.fromString(body, status);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('§695 social cards parse: portal/art/audio, dedupe, author', () {
    final List<FeedItem> items = parseNewgroundsSocialFeed(_socialHtml);
    expect(items.length, 3);
    expect(items[0].title, 'Cool Movie');
    expect(items[0].link, 'https://www.newgrounds.com/portal/view/987654');
    expect(items[0].kind, FeedItemKind.video);
    expect(items[0].imageUrl, contains('ngfiles.com'));
    expect(items[0].authorName, 'artistone');
    expect(items[0].authorUrl, 'https://artistone.newgrounds.com');
    expect(items[0].published, DateTime.utc(2026, 12, 18, 10));
    expect(items[0].feedUrl, newgroundsSocialFeedUrl);
    expect(items[1].title, 'Sunset Study');
    expect(items[1].kind, FeedItemKind.article);
    expect(items[1].imageUrl, startsWith('https://art.ngfiles.com/'));
    expect(items[1].authorName, 'artisttwo');
    expect(items[2].kind, FeedItemKind.audio);
    expect(items[2].nsfw, isTrue);
  });

  test('§695 session matrix: guest jar is not a sign-in', () {
    expect(hasNewgroundsSession(null), isFalse);
    expect(
      hasNewgroundsSession({'Cookie': 'cf_clearance=abc; _ga=xyz'}),
      isFalse,
    );
    expect(hasNewgroundsSession({'Cookie': 'NG_session=abc'}), isTrue);
    // Preset auth stays guest + optional web, no API key.
    expect(sourceGuestAllowed('https://www.newgrounds.com'), isTrue);
    expect(sourceWebsiteSessionOnly('https://www.newgrounds.com'), isTrue);
    expect(sourceOffersApiKeyField('https://www.newgrounds.com'), isFalse);
  });

  test('§695 fetch without session errors honestly, no request', () async {
    final _FakeAdapter adapter = _FakeAdapter(_socialHtml);
    final Dio dio = Dio()..httpClientAdapter = adapter;
    await expectLater(
      fetchNewgroundsSocialFeed(headers: null, dio: dio),
      throwsA(
        isA<FeedParseException>().having(
          (e) => e.message,
          'message',
          contains('Sign in on Newgrounds first'),
        ),
      ),
    );
    expect(adapter.last, isNull);
  });

  test('§695 fetch sends the cookie only to /social', () async {
    final _FakeAdapter adapter = _FakeAdapter(_socialHtml);
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<FeedItem> items = await fetchNewgroundsSocialFeed(
      headers: const {'Cookie': 'NG_session=abc'},
      dio: dio,
    );
    expect(items.length, 3);
    expect(adapter.last!.uri.toString(), newgroundsSocialPageUrl);
    expect(adapter.last!.headers['cookie'], 'NG_session=abc');
  });

  test('§695 login wall and empty page are honest errors', () async {
    const String wall =
        '<html><form><input type="password"></form> '
        '<a href="/login">Log In</a></html>';
    expect(newgroundsSocialIsLoginWall(wall), isTrue);
    final Dio dio = Dio()..httpClientAdapter = _FakeAdapter(wall);
    await expectLater(
      fetchNewgroundsSocialFeed(
        headers: const {'Cookie': 'NG_session=abc'},
        dio: dio,
      ),
      throwsA(
        isA<FeedParseException>().having(
          (e) => e.message,
          'message',
          contains('session expired'),
        ),
      ),
    );
    final Dio empty = Dio()
      ..httpClientAdapter = _FakeAdapter('<html><body>hi</body></html>');
    await expectLater(
      fetchNewgroundsSocialFeed(
        headers: const {'Cookie': 'NG_session=abc'},
        dio: empty,
      ),
      throwsA(
        isA<FeedParseException>().having(
          (e) => e.message,
          'message',
          contains('HAR'),
        ),
      ),
    );
  });

  test('§695 recommendation first in the Newgrounds group', () {
    final List<FeedRecommendation> group = recommendedFeeds
        .where(isNewgroundsFeedRecommendation)
        .toList();
    expect(group.first.name, newgroundsSocialFeedTitle);
    expect(group.first.url, newgroundsSocialFeedUrl);
    expect(group.length, 7);
    expect(group.every(isGroupedFeedRecommendation), isTrue);
  });

  test('§695 bare FeedClient fetch asks for sign-in', () async {
    await expectLater(
      FeedClient(dio: Dio()).fetchFeed(newgroundsSocialFeedUrl),
      throwsA(
        isA<FeedParseException>().having(
          (e) => e.message,
          'message',
          contains('Sign in on Newgrounds first'),
        ),
      ),
    );
  });
}
