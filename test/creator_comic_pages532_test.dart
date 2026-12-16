import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §532 (Okami, 2026-12-16): imported Creator comic — page 1
/// only a low-resolution thumbnail, no page complete, every
/// page "Could not load" (posts 4939171…). Each source page
/// missing sample/full must bring its full post detail.
void main() {
  test('§532 preview-only and tier-less pages need full detail', () {
    expect(
      creatorComicPageNeedsDetail(
        const CreatorComicPage(
          title: 'Post 4939171',
          host: 'e621.net',
          sourcePostId: 4939171,
          previewUrl: 'https://static1.e621.net/data/preview/x.jpg',
        ),
      ),
      isTrue,
    );
    expect(
      creatorComicPageNeedsDetail(
        const CreatorComicPage(
          title: 'Post 4939172',
          host: 'https://e621.net',
          sourcePostId: 4939172,
        ),
      ),
      isTrue,
    );
    expect(
      creatorComicPageNeedsDetail(
        const CreatorComicPage(
          title: 'complete',
          host: 'e621.net',
          sourcePostId: 1,
          previewUrl: 'p',
          sampleUrl: 's',
          fullUrl: 'f',
        ),
      ),
      isFalse,
    );
    // Local file pages never resolve from a source.
    expect(
      creatorComicPageNeedsDetail(
        const CreatorComicPage(title: 'local', fileName: 'a.png'),
      ),
      isFalse,
    );
  });

  test('§532 tier chain falls back instead of Could not load', () {
    const CreatorComicPage page = CreatorComicPage(
      title: 'p',
      previewUrl: 'preview',
      sampleUrl: 'sample',
      fullUrl: 'full',
      imageUrl: 'sample',
    );
    expect(creatorComicPageTierUrls(page), ['sample', 'preview', 'full']);
    expect(creatorComicPageTierUrls(page, full: true), [
      'full',
      'sample',
      'preview',
    ]);
  });

  test('§532 backfill derives host/id from postUrl beside preview', () {
    final CreatorComic comic = backfillCreatorComic(
      const CreatorComic(
        id: 'c1',
        title: 'Imported',
        pages: [
          CreatorComicPage(
            title: 'Page 1',
            previewUrl: 'https://static1.e621.net/data/preview/x.jpg',
            postUrl: 'https://e621.net/posts/4939171',
          ),
        ],
      ),
    );
    expect(comic.pages.single.sourcePostId, 4939171);
    expect(comicBareHost(comic.pages.single.host!), 'e621.net');
    expect(creatorComicPageNeedsDetail(comic.pages.single), isTrue);
  });
}
