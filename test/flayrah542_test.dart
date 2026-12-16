// ignore_for_file: missing_whitespace_between_adjacent_strings
import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §542: tapping a Flayrah link inside its own feed (Growl →
/// "NYC Furmeets" → /9310/stroll-above-big-apple) opened the
/// embedded browser with the whole site instead of adapting
/// the linked article like a feed item.
void main() {
  const String paragraph =
      'It was a Sunday morning, and dozens of furries squished '
      'together at the back of Moynihan Train Hall in New York '
      'City, waiting for the second fursuit walk around '
      'Manhattan to set out along the High Line. ';
  final String bodyText = paragraph * 4;

  String flayrahPage() =>
      '<html><head><title>A Stroll Above The Big Apple | flayrah</title>'
      '<meta property="og:title" '
      'content="A Stroll Above The Big Apple | flayrah">'
      '<meta property="og:image" '
      'content="https://www.flayrah.com/sites/default/files/u/EberraWolf/walk.jpeg">'
      '</head><body>'
      '<div id="header"><div class="logo">flayrah</div>'
      '<nav>furry movies art science</nav></div>'
      '<div id="featured"><h2>Featured: Furrydelphia</h2></div>'
      '<div id="page"><div id="main"><div id="content">'
      '<div id="node-9310" class="node node-article">'
      '<h1>A Stroll Above The Big Apple</h1>'
      '<div class="submitted">Posted by EberraWolf</div>'
      '<div class="content">'
      '<div class="field field-name-body field-type-text-with-summary">'
      '<div class="field-items"><div class="field-item even">'
      '<p><img src="https://www.flayrah.com/sites/default/files/u/EberraWolf/walk.jpeg"></p>'
      '<p>$bodyText</p>'
      '<p>See also <a href="https://www.flayrah.com/9675/growl">Growl</a>.</p>'
      '</div></div></div>'
      '<div class="field field-name-field-tags"><a>New York</a></div>'
      '</div></div>'
      '<div id="comments"><div class="comment"><p>Great walk!</p></div></div>'
      '</div></div></div>'
      '<div id="footer">flayrah footer</div>'
      '</body></html>';

  test('Flayrah Drupal 7 body extracts without site chrome', () {
    final String? body = extractArticleBodyHtml(flayrahPage());
    expect(body, isNotNull);
    expect(body, contains('Moynihan Train Hall'));
    expect(body, contains('walk.jpeg'));
    expect(body, contains('https://www.flayrah.com/9675/growl'));
    expect(body, isNot(contains('Featured')));
    expect(body, isNot(contains('furry movies art')));
    expect(body, isNot(contains('Great walk')));
    expect(body, isNot(contains('flayrah footer')));
  });

  test('unknown container falls back to the paragraph block', () {
    final String? body = extractArticleBodyHtml(
      '<html><body><div class="masthead">Site menu and featured '
      'stories that are not the article at all, repeated.</div>'
      '<div class="story-wrap"><div class="story-text">'
      '<p>$bodyText</p><p>$bodyText</p>'
      '</div></div>'
      '<div class="rail">Sidebar links</div></body></html>',
    );
    expect(body, isNotNull);
    expect(body, contains('Moynihan Train Hall'));
    expect(body, isNot(contains('Site menu')));
    expect(body, isNot(contains('Sidebar links')));
  });

  test('linked Flayrah article adapts in-app, retrying as a browser', () async {
    int requests = 0;
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests++;
          if (requests == 1) {
            // App-agent read walled off: no extractable body.
            handler.resolve(
              Response<String>(
                requestOptions: options,
                data: '<html><body>Checking your browser</body></html>',
                statusCode: 403,
              ),
            );
          } else {
            expect(options.headers['user-agent'], contains('Mozilla/5.0'));
            handler.resolve(
              Response<String>(
                requestOptions: options,
                data: flayrahPage(),
                statusCode: 200,
              ),
            );
          }
        },
      ),
    );
    final FeedItem item = await FeedClient(dio: dio).fetchFullArticle(
      linkedArticleItem('https://www.flayrah.com/9310/stroll-above-big-apple'),
    );
    expect(requests, 2);
    expect(item.isExcerpt, isFalse);
    expect(item.title, 'A Stroll Above The Big Apple');
    expect(item.content, contains('Moynihan Train Hall'));
    expect(item.content, isNot(contains('Featured')));
    expect(item.imageUrl, contains('walk.jpeg'));
  });

  test('a 404 linked article stays an honest excerpt, no retry', () async {
    int requests = 0;
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests++;
          handler.resolve(
            Response<String>(
              requestOptions: options,
              data: 'not found',
              statusCode: 404,
            ),
          );
        },
      ),
    );
    final FeedItem item = await FeedClient(
      dio: dio,
    ).fetchFullArticle(linkedArticleItem('https://www.flayrah.com/9999/nope'));
    expect(requests, 1);
    expect(item.isExcerpt, isTrue);
    expect(item.hasContent, isFalse);
  });
}
