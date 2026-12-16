import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/feed_client.dart';
import 'package:e1547/studio/data/feed_parser.dart';
import 'package:flutter_test/flutter_test.dart';

/// §560 (Okami 2026-12-16): Global Furry Television export
/// was incomplete — only the feed excerpt. Share/Export now
/// resolves excerpt items to the full article first, like
/// reader open and Download already did.
void main() {
  const String link = 'https://globalfurrytv.news.blog/2026/12/16/example/';
  FeedItem excerptItem() => const FeedItem(
    title: 'Example',
    link: link,
    summary: '短い字幕',
    content: '<p>短い字幕</p>',
    imageUrl: 'https://example.com/cover.jpg',
    isExcerpt: true,
    tags: ['news'],
    feedTitle: 'Global Furry Television',
    feedUrl: 'https://globalfurrytv.news.blog/feed/',
  );

  test('GFTV short feed body is an excerpt', () {
    expect(feedContentIsExcerpt('<p>短い字幕</p>', link), isTrue);
  });

  test('export resolution brings full body and every image', () async {
    final String fullBody =
        '<p>${'Full article paragraph. ' * 30}</p>'
        '<img src="https://example.com/one.jpg"> '
        '<p>${'More of the article. ' * 30}</p>'
        '<img src="/two.jpg">';
    final FeedItem resolved = await resolveFeedItemForExport(
      excerptItem(),
      resolver: (item) async => item.copyWith(content: fullBody),
    );
    expect(resolved.isExcerpt, isFalse);
    expect(resolved.feedTitle, 'Global Furry Television');
    expect(resolved.exportBody, contains('Full article paragraph.'));
    expect(resolved.exportBody, isNot(contains('excerpt from the feed')));
    expect(resolved.exportImages, [
      'https://example.com/cover.jpg',
      'https://example.com/one.jpg',
      'https://globalfurrytv.news.blog/two.jpg',
    ]);
  });

  test('complete item is not resolved again', () async {
    bool called = false;
    final FeedItem complete = excerptItem().copyWith(
      content: '<p>${'Complete body. ' * 40}</p>',
      isExcerpt: false,
    );
    final FeedItem resolved = await resolveFeedItemForExport(
      complete,
      resolver: (item) async {
        called = true;
        return item;
      },
    );
    expect(called, isFalse);
    expect(identical(resolved, complete), isTrue);
  });

  test('failed resolution keeps honest excerpt', () async {
    final FeedItem resolved = await resolveFeedItemForExport(
      excerptItem(),
      resolver: (item) async => throw StateError('offline'),
    );
    expect(resolved.isExcerpt, isTrue);
    expect(resolved.exportBody, contains('excerpt from the feed'));
  });
}
