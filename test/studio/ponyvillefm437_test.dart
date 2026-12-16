import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §437: PonyvilleFM News as a Brony feed. The station has
/// no RSS, so the news list page is read in the app and
/// older posts paginate with ?page=2, ?page=3, …
void main() {
  String post({
    required String slug,
    required int id,
    required String title,
    required String author,
    required String date,
    String body = '<p>Station news body.</p>',
    String extra = '',
  }) =>
      '<article> '
      '<img src="https://s3-eu-west-1.amazonaws.com/ponyvillefm-public/images/avatars/1_1729866590.png"> '
      '<h2><a href="/news/$slug.$id">$title</a></h2> '
      '<p>Posted by <a href="/user/$author">$author</a> on $date</p>'
      '$extra$body '
      '</article>';

  final String page1 =
      '<html><body><h1>News</h1> '
      '${post(slug: 'pvfm-10th-anniversary', id: 41, title: "PVFM's 10th Anniversary Weekend", author: 'Maisy', date: '9th January 2021')}'
      '<a href="/news?page=2">Older</a>'
      ' </body></html>';
  final String page2 =
      '<html><body><h1>News</h1> '
      '${post(slug: 'just-a-small-update', id: 40, title: 'Just a small update...', author: 'Maisy', date: '3rd March 2018', extra: '<p><img src="/images/player.png"></p>')}'
      '${post(slug: 'ponies-at-dawn', id: 38, title: 'Ponies at Dawn', author: 'Kyderra', date: '12th November 2015')}'
      '<a href="/news?page=3">Older</a>'
      ' </body></html>';

  test('§437 recommendation sits in Brony as News', () {
    final FeedRecommendation news = recommendedFeeds.singleWhere(
      (r) => r.name == 'PonyvilleFM News',
    );
    expect(news.topic, FeedTopic.brony);
    expect(news.category, FeedCategory.news);
    expect(news.url, 'https://ponyvillefm.com/news');
    expect(news.note, contains('No RSS'));
  });

  test('§437 parser reads title, author, date, cover and body', () {
    final FeedParseResult result = parsePonyvilleFmNews(
      page2,
      feedUrl: ponyvilleFmNewsUrl,
    );
    expect(result.title, 'PonyvilleFM News');
    expect(result.items.length, 2);
    final FeedItem first = result.items.first;
    expect(first.title, 'Just a small update...');
    expect(first.link, 'https://ponyvillefm.com/news/just-a-small-update.40');
    expect(first.authorName, 'Maisy');
    expect(first.authorUrl, 'https://ponyvillefm.com/user/Maisy');
    expect(first.authorAvatarUrl, contains('/avatars/'));
    expect(first.published, DateTime(2018, 3, 3));
    // Cover is the post image, never the author avatar.
    expect(first.imageUrl, 'https://ponyvillefm.com/images/player.png');
    expect(first.content, contains('Station news body.'));
    expect(first.content, isNot(contains('Posted by')));
    expect(first.content, isNot(contains('/avatars/')));
    expect(result.items.last.published, DateTime(2015, 11, 12));
  });

  test('§437 next page follows ?page=2 pagination', () {
    expect(
      ponyvilleFmNextPageUrl(page1, ponyvilleFmNewsUrl),
      'https://ponyvillefm.com/news?page=2',
    );
    expect(
      ponyvilleFmNextPageUrl(page2, 'https://ponyvillefm.com/news?page=2'),
      'https://ponyvillefm.com/news?page=3',
    );
    // No pagination links rendered: still the following page.
    expect(
      ponyvilleFmNextPageUrl('<html><body></body></html>', ponyvilleFmNewsUrl),
      'https://ponyvillefm.com/news?page=2',
    );
    expect(isPonyvilleFmNewsUrl('https://ponyvillefm.com/news?page=2'), isTrue);
    expect(isPonyvilleFmNewsUrl('https://ponyvillefm.com/player'), isFalse);
  });

  test('§437 client walks ?page=2 and dedupes', () async {
    final List<String> requested = [];
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final String url = options.uri.toString();
          requested.add(url);
          final String body = url.contains('page=2')
              ? page2
              : url.contains('page=3')
              ? page2
              : page1;
          handler.resolve(
            Response<String>(
              requestOptions: options,
              data: body,
              statusCode: 200,
            ),
          );
        },
      ),
    );
    final FeedParseResult result = await FeedClient(
      dio: dio,
    ).fetchFeed(ponyvilleFmNewsUrl);
    expect(requested.first, ponyvilleFmNewsUrl);
    expect(requested, contains('https://ponyvillefm.com/news?page=2'));
    expect(result.items.map((item) => item.title), [
      "PVFM's 10th Anniversary Weekend",
      'Just a small update...',
      'Ponies at Dawn',
    ]);
  });

  test('§437 a page with no posts fails honestly', () {
    expect(
      () => parsePonyvilleFmNews(
        '<html><body><h1>News</h1><p>Nothing here.</p></body></html>',
        feedUrl: ponyvilleFmNewsUrl,
      ),
      throwsA(isA<FeedParseException>()),
    );
  });
}
