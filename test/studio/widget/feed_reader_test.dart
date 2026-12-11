import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Reader tests: the pure HTML helpers (sanitization, the
/// document builder, the YouTube embed) plus the page itself
/// with its content seam — the real WebView is a platform view
/// and cannot run in a widget test, so the page test swaps it
/// for a stub and asserts the reader opens with the right item.
void main() {
  const FeedItem article = FeedItem(
    title: 'Test article',
    link: 'https://example.com/article',
    summary: 'A short summary.',
    content: '<p>Hello <b>world</b></p><img src="/pic.jpg">',
    imageUrl: 'https://example.com/pic.jpg',
    feedTitle: 'Example feed',
    feedUrl: 'https://example.com/feed',
  );

  const Color background = Color(0xFF121212);
  const Color foreground = Color(0xFFE6E6E6);
  const Color muted = Color(0xFF9A9A9A);
  const Color link = Color(0xFF8AB4F8);

  String buildHtml(FeedItem item) => buildFeedReaderHtml(
    item: item,
    background: background,
    foreground: foreground,
    muted: muted,
    link: link,
  );

  group('sanitizeFeedHtml', () {
    test('removes scripts, styles and event handlers', () {
      const String html =
          '<p onclick="evil()">Hi</p><script>alert(1)</script>'
          ' <style>.x{color:red}</style><a href="javascript:evil()">x</a>';
      final String clean = sanitizeFeedHtml(html);
      expect(clean, isNot(contains('<script')));
      expect(clean, isNot(contains('alert')));
      expect(clean, isNot(contains('<style')));
      expect(clean, isNot(contains('onclick')));
      expect(clean, isNot(contains('javascript:')));
      expect(clean, contains('<p>Hi</p>'));
      expect(clean, contains('href="blocked:'));
    });

    test('keeps images, video and YouTube embeds', () {
      const String html =
          '<img src="https://example.com/a.jpg">'
          ' <video controls src="https://example.com/v.mp4"></video>'
          ' <iframe src="https://www.youtube.com/embed/abc"></iframe>';
      final String clean = sanitizeFeedHtml(html);
      expect(clean, contains('<img'));
      expect(clean, contains('<video'));
      expect(clean, contains('youtube.com/embed/abc'));
    });
    test('flags render inline-small, comic thumb upgrades to full', () {
      const String html =
          '<p><img src="/images/flags/es.png" width="20"> '
          '<a href="https://example.com/comic/page1.jpg">'
          '<img src="https://example.com/comic/thumb1.jpg"></a> '
          '<img src="https://example.com/a-320.jpg" '
          'srcset="https://example.com/a-320.jpg 320w, '
          'https://example.com/a-1024.jpg 1024w"></p>';
      final String clean = sanitizeFeedHtml(html);
      expect(clean, contains('class="inline-icon"'));
      expect(clean, contains('src="https://example.com/comic/page1.jpg"'));
      expect(clean, isNot(contains('thumb1.jpg')));
      expect(clean, contains('src="https://example.com/a-1024.jpg"'));
      expect(buildHtml(article), contains('img.inline-icon'));
    });
  });

  group('youTubeEmbedUrl', () {
    test('watch, short and youtu.be links become embeds', () {
      expect(
        youTubeEmbedUrl('https://www.youtube.com/watch?v=o4SSoURPODY'),
        'https://www.youtube.com/embed/o4SSoURPODY',
      );
      expect(
        youTubeEmbedUrl('https://youtu.be/dQw4w9WgXcQ'),
        'https://www.youtube.com/embed/dQw4w9WgXcQ',
      );
      expect(
        youTubeEmbedUrl('https://www.youtube.com/shorts/abc123'),
        'https://www.youtube.com/embed/abc123',
      );
      expect(youTubeEmbedUrl('https://example.com/article'), isNull);
    });
  });

  group('buildFeedReaderHtml', () {
    test('renders the body with a base tag and theme colors', () {
      final String html = buildHtml(article);
      expect(html, contains('<base href="https://example.com/article">'));
      expect(html, contains('background:#121212'));
      expect(html, contains('color:#e6e6e6'));
      expect(html, contains('Hello <b>world</b>'));
      // The relative image stays relative — the <base> tag
      // resolves it against the article URL in the WebView.
      expect(html, contains('<img src="/pic.jpg">'));
      expect(html, contains('Example feed • Article'));
    });

    test('a video item gets a YouTube embed above the body', () {
      const FeedItem video = FeedItem(
        title: 'A video',
        link: 'https://www.youtube.com/watch?v=o4SSoURPODY',
        content: '<p>Watch this.</p>',
        kind: FeedItemKind.video,
        feedTitle: 'YT',
        feedUrl: 'https://www.youtube.com/feeds/videos.xml',
      );
      expect(
        buildHtml(video),
        contains('https://www.youtube.com/embed/o4SSoURPODY'),
      );
    });

    test('an audio item gets an audio player for its enclosure', () {
      const FeedItem audio = FeedItem(
        title: 'An episode',
        link: 'https://example.com/ep42',
        content: '<p>Shownotes.</p>',
        mediaUrl: 'https://example.com/ep42.mp3',
        kind: FeedItemKind.audio,
        feedTitle: 'FM',
        feedUrl: 'https://example.com/rss',
      );
      final String html = buildHtml(audio);
      expect(html, contains('<audio controls'));
      expect(html, contains('https://example.com/ep42.mp3'));
    });

    test('a video file gets a video player', () {
      const FeedItem video = FeedItem(
        title: 'A vlog',
        link: 'https://example.com/ep41',
        content: '<p>Watch.</p>',
        mediaUrl: 'https://example.com/ep41.mp4',
        kind: FeedItemKind.video,
        feedTitle: 'FM',
        feedUrl: 'https://example.com/rss',
      );
      final String html = buildHtml(video);
      expect(html, contains('<video controls'));
      expect(html, contains('https://example.com/ep41.mp4'));
    });

    test('no media block when the body already has its own player', () {
      const FeedItem video = FeedItem(
        title: 'A video',
        link: 'https://www.youtube.com/watch?v=o4SSoURPODY',
        content:
            '<p>Watch</p><iframe src="https://www.youtube.com/embed/o4SSoURPODY"></iframe>',
        kind: FeedItemKind.video,
        feedTitle: 'YT',
        feedUrl: 'https://www.youtube.com/feeds/videos.xml',
      );
      final String html = buildHtml(video);
      expect('youtube.com/embed/o4SSoURPODY'.allMatches(html).length, 1);
    });
  });

  group('linked article reinterpretation', () {
    test('a tapped link becomes an excerpt reader item', () {
      final FeedItem item = linkedArticleItem(
        'https://furryrefuge.example/story/1',
      );
      expect(item.link, 'https://furryrefuge.example/story/1');
      expect(item.isExcerpt, isTrue);
      expect(item.hasContent, isFalse);
      expect(item.title, 'furryrefuge.example');
    });

    test('title and image come from the linked page itself', () {
      const String page =
          '<html><head><title>Site — Story</title>'
          ' <meta property="og:title" content="The linked story">'
          ' <meta property="og:image" content="/cover.jpg"></head>'
          ' <body><h1>Heading</h1></body></html>';
      expect(extractArticleTitle(page), 'The linked story');
      expect(
        extractArticleImageUrl(page, 'https://example.com/story/1'),
        'https://example.com/cover.jpg',
      );
    });
  });

  group('FeedReaderPage', () {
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

    testWidgets('renders the stub content and the browser action', (
      tester,
    ) async {
      await tester.pumpWidget(
        env.app(
          FeedReaderPage(
            item: article,
            contentBuilder: (context, item) =>
                Text('reader-stub:${item.title}'),
          ),
          providers: [Provider<AppStorage>.value(value: storage)],
        ),
      );
      await tester.pump();
      expect(find.text('reader-stub:Test article'), findsOneWidget);
      expect(find.text('Test article'), findsOneWidget);
      // Browse + Copy link on top (Okami rule 2026-12-11).
      expect(find.byTooltip('Browse'), findsOneWidget);
      expect(find.byTooltip('Copy link'), findsOneWidget);
    });

    testWidgets('the reader shows the like and quick-save buttons', (
      tester,
    ) async {
      final StudioRepository studio = StudioRepository(database: env.sqlite);
      await studio.clearFeedMark(article.link);
      await tester.pumpWidget(
        env.app(
          FeedReaderPage(
            item: article,
            contentBuilder: (context, item) =>
                Text('reader-stub:${item.title}'),
          ),
          providers: [Provider<AppStorage>.value(value: storage)],
        ),
      );
      await tester.pump();
      expect(find.byTooltip('Add to favorites'), findsOneWidget);
      expect(find.byTooltip('Save options'), findsOneWidget);

      await tester.tap(find.byTooltip('Add to favorites'));
      await tester.runAsync(() async {
        for (int i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          final FeedMark? mark = await studio.getFeedMark(article.link);
          if (mark?.favorite == true) break;
        }
      });
      expect((await studio.getFeedMark(article.link))?.favorite, isTrue);
      await studio.clearFeedMark(article.link);
    });
  });
}
