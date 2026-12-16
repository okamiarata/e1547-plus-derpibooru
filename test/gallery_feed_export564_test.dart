import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §564 SoFurry feed export image without the rest, Gallery
/// rest without image; §565 FA feed export incomplete,
/// Gallery fine; §566 imported comic page 1 thumbnail, rest
/// black (phone 2026-12-16).
Post _post({
  required String description,
  String? file,
  String? sample,
  String? preview,
  String ext = 'png',
}) => Post(
  id: 42,
  file: file,
  sample: sample,
  preview: preview,
  width: 1200,
  height: 900,
  ext: ext,
  size: 1234,
  variants: null,
  tags: const {
    'artist': ['someartist'],
    'general': ['dragon', 'comic'],
  },
  uploaderId: 7,
  uploaderName: 'someartist',
  createdAt: DateTime.utc(2026, 12, 16),
  updatedAt: null,
  score: 10,
  vote: null,
  isDeleted: false,
  rating: Rating.s,
  favCount: 3,
  isFavorited: false,
  commentCount: 1,
  description: description,
  sources: const ['https://sofurry.com/s/abc123'],
  pools: null,
  relationships: const Relationships(
    parentId: null,
    hasChildren: false,
    hasActiveChildren: null,
    children: [],
  ),
);

void main() {
  _importUrlTests();
  _poolExportTests();
  _comicExportTests();
  test('§564 SoFurry Gallery document keeps extensionless image', () {
    final PostDocument doc = postDocument(
      _post(
        description: 'Dragon page\nThe full description body.',
        file: 'https://sofurryfiles.com/std/content/abc123',
        sample: 'https://sofurryfiles.com/std/content/abc123-sample',
        preview: 'https://sofurryfiles.com/std/content/abc123-thumb',
      ),
      host: 'sofurry.com',
    );
    expect(doc.imageUrls, ['https://sofurryfiles.com/std/content/abc123']);
    expect(doc.body, contains('The full description body.'));
    expect(doc.body, isNot(contains('- File:')));
    expect(doc.tags, containsAll(['dragon', 'comic']));
  });

  test('§564 known non-image file still excluded and listed', () {
    final PostDocument doc = postDocument(
      _post(
        description: 'Song\nLyrics here.',
        file: 'https://sofurryfiles.com/std/content/song.mp3',
        sample: 'https://sofurryfiles.com/std/content/cover',
        preview: 'https://sofurryfiles.com/std/content/cover-thumb',
        ext: 'mp3',
      ),
      host: 'sofurry.com',
    );
    expect(doc.imageUrls, ['https://sofurryfiles.com/std/content/cover-thumb']);
    expect(doc.body, contains('- File:'));
  });

  test('§564/§565 FA and SoFurry feed stubs need post resolution', () {
    const FeedItem fa = FeedItem(
      title: 'Dragon page',
      link: 'https://www.furaffinity.net/view/12345/',
      summary: 'by someartist',
      imageUrl: 'https://t.furaffinity.net/12345@600-1.jpg',
      feedTitle: 'FurAffinity',
      feedUrl: 'furaffinity://feed?content=both',
    );
    const FeedItem sofurry = FeedItem(
      title: 'Dragon page',
      link: 'https://sofurry.com/s/abc123',
      summary: 'by someartist',
      content:
          '<p><img src="https://sofurryfiles.com/thumb.webp"></p>'
          '<p>by someartist</p><p>Dragon page</p>',
      imageUrl: 'https://sofurryfiles.com/thumb.webp',
      feedTitle: 'SoFurry feed — Submissions',
      feedUrl: 'sofurry://feed',
    );
    const FeedItem tag = FeedItem(
      title: 'Dragon page',
      link: 'https://e621.net/posts/999',
      imageUrl: 'https://static1.e621.net/data/sample/x.jpg',
      feedTitle: 'e621.net',
      feedUrl: 'https://e621.net',
    );
    expect(galleryFeedItemNeedsPostResolution(fa), isTrue);
    expect(galleryFeedItemNeedsPostResolution(sofurry), isTrue);
    expect(galleryFeedItemNeedsPostResolution(tag), isTrue);
  });

  test('§565 real article linking a post keeps its own body', () {
    const FeedItem article = FeedItem(
      title: 'News article',
      link: 'https://www.furaffinity.net/view/12345/',
      content: '<p>A long article body about the submission.</p>',
      feedTitle: 'Flayrah',
      feedUrl: 'https://www.flayrah.com/rss.xml',
    );
    const FeedItem rule34 = FeedItem(
      title: 'x',
      link: 'https://rule34.xxx/index.php?page=post&s=view&id=1',
      feedTitle: 'x',
      feedUrl: 'https://rule34.xxx',
    );
    expect(galleryFeedItemNeedsPostResolution(article), isFalse);
    expect(galleryFeedItemNeedsPostResolution(rule34), isFalse);
  });

  test('§565 resolved FA feed document is complete like Gallery', () {
    const FeedItem fa = FeedItem(
      title: 'Dragon page',
      link: 'https://www.furaffinity.net/view/12345/',
      summary: 'by someartist',
      imageUrl: 'https://t.furaffinity.net/12345@600-1.jpg',
      feedTitle: 'FurAffinity',
      feedUrl: 'furaffinity://feed?content=both',
    );
    final PostDocument doc = galleryFeedExportDocument(
      fa,
      _post(
        description: 'Dragon page\nFull FA description.',
        file: 'https://d.furaffinity.net/art/someartist/1.png',
        sample: 'https://t.furaffinity.net/12345@600-1.jpg',
        preview: 'https://t.furaffinity.net/12345@200-1.jpg',
      ),
      host: 'furaffinity.net',
    );
    expect(doc.title, 'Dragon page');
    expect(doc.body, contains('Full FA description.'));
    expect(doc.body, contains('Artist: someartist'));
    expect(doc.imageUrls, ['https://d.furaffinity.net/art/someartist/1.png']);
    expect(doc.tags, contains('dragon'));
  });

  test('§566 stale thumbnail tiers and postUrl-only pages resolve', () {
    // Page 1: preview stored as every tier.
    expect(
      creatorComicPageNeedsDetail(
        const CreatorComicPage(
          title: 'Page 1',
          host: 'e621.net',
          sourcePostId: 1,
          previewUrl: 'https://cdn/thumb.jpg',
          sampleUrl: 'https://cdn/thumb.jpg',
          fullUrl: 'https://cdn/thumb.jpg',
        ),
      ),
      isTrue,
    );
    // Rest: no tiers, only the post URL persisted.
    expect(
      creatorComicPageNeedsDetail(
        const CreatorComicPage(
          title: 'Page 2',
          postUrl: 'https://e621.net/posts/4939172',
        ),
      ),
      isTrue,
    );
    // Post page stored as a tier is not an image tier.
    expect(
      creatorComicPageNeedsDetail(
        const CreatorComicPage(
          title: 'Page 3',
          host: 'e621.net',
          sourcePostId: 3,
          previewUrl: 'https://cdn/thumb3.jpg',
          sampleUrl: 'https://e621.net/posts/3',
          fullUrl: 'https://cdn/full3.jpg',
          postUrl: 'https://e621.net/posts/3',
        ),
      ),
      isTrue,
    );
    // Complete distinct tiers stay resolved.
    expect(
      creatorComicPageNeedsDetail(
        const CreatorComicPage(
          title: 'Page 4',
          host: 'e621.net',
          sourcePostId: 4,
          previewUrl: 'https://cdn/thumb4.jpg',
          sampleUrl: 'https://cdn/sample4.jpg',
          fullUrl: 'https://cdn/full4.jpg',
        ),
      ),
      isFalse,
    );
  });
}

// §567 import comic by source + page URL (Creator/Fiction).
void _importUrlTests() {
  test('§567 page, pool and folder URLs parse for import', () {
    final page = parseComicImportUrl('https://e621.net/posts/4939171');
    expect(page?.host, 'e621.net');
    expect(page?.postId, 4939171);
    expect(page?.poolKey, isNull);
    final faPage = parseComicImportUrl(
      'https://www.furaffinity.net/view/12345/',
    );
    expect(faPage?.host, 'furaffinity.net');
    expect(faPage?.postId, 12345);
    final pool = parseComicImportUrl('https://e621.net/pools/777');
    expect(pool?.poolKey, '777');
    final sfFolder = parseComicImportUrl(
      'https://sofurry.com/u/someartist/gallery?folder=abc123',
    );
    expect(sfFolder?.poolKey, 'sf-folder:someartist:abc123');
    expect(parseComicImportUrl('https://example.com/about'), isNull);
    expect(
      parseComicImportUrl('https://rule34.xxx/index.php?page=post&s=view&id=1'),
      isNull,
    );
  });
}

// §568 pools export URL instead of image.
void _poolExportTests() {
  test('§568 pool pages embed image, caption links post', () {
    final String body = poolExportBody(
      [
        _post(
          description: 'Page one',
          sample: 'https://cdn.example/sample1.jpg',
          preview: 'https://cdn.example/thumb1.jpg',
        ),
        _post(
          description: 'Page two',
          file: 'https://sofurryfiles.com/std/content/page2',
        ),
      ],
      description: 'A comic pool',
      postUrlFor: (page) => 'https://e621.net/posts/${page.id}',
    );
    expect(body, contains('![Page 1](https://cdn.example/sample1.jpg)'));
    expect(
      body,
      contains('![Page 2](https://sofurryfiles.com/std/content/page2)'),
    );
    expect(body, contains('[Post #42](https://e621.net/posts/42)'));
    // No bare post URL line standing in for an image.
    expect(body, isNot(contains('\nhttps://e621.net/posts/42')));
  });
}

// §569 comic export Creator/Fiction.
void _comicExportTests() {
  test('§569 full page images, large cover and info', () {
    const CreatorComic comic = CreatorComic(
      id: 'c1',
      title: 'Dragon Comic',
      coverUrl: 'https://cdn.example/thumb1.jpg',
      coverPostUrl: 'https://e621.net/posts/1',
      scope: 'fiction',
      pages: [
        CreatorComicPage(
          title: 'Page one',
          previewUrl: 'https://cdn.example/thumb1.jpg',
          sampleUrl: 'https://cdn.example/sample1.jpg',
          fullUrl: 'https://cdn.example/full1.png',
          artist: 'someartist',
          host: 'https://e621.net',
          sourcePostId: 1,
          postUrl: 'https://e621.net/posts/1',
          width: 1600,
          height: 1200,
        ),
      ],
      chapters: [
        CreatorComicChapter(
          id: 'ch1',
          title: 'Chapter 2',
          pages: [
            CreatorComicPage(
              title: 'Page two',
              previewUrl: 'https://cdn.example/thumb2.jpg',
              fullUrl: 'https://cdn.example/full2.png',
              postUrl: 'https://e621.net/posts/2',
            ),
          ],
        ),
      ],
    );
    expect(creatorComicExportCover(comic), 'https://cdn.example/full1.png');
    final String body = creatorComicExportBody(comic);
    expect(body, contains('## Details'));
    expect(body, contains('- Pages: 2'));
    expect(body, contains('Fiction Comics'));
    expect(body, contains('![Page 1](https://cdn.example/full1.png)'));
    expect(body, contains('![Page 2](https://cdn.example/full2.png)'));
    expect(body, contains('by someartist'));
    expect(body, contains('1600×1200'));
    expect(body, contains('## Chapter 2 (1 pages)'));
    expect(body, isNot(contains('thumb1.jpg')));
  });
}
