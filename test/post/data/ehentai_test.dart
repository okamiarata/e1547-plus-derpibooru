import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// E-Hentai / ExHentai Custom Host tests (§213). Synthetic
/// shapes only; nothing touches the live sites.
void main() {
  setUpAll(initializeTestApp);

  Map<String, dynamic> metadata({
    int gid = 123456,
    String category = 'Doujinshi',
    List<String> tags = const [
      'artist:some artist',
      'group:some circle',
      'parody:original',
      'language:english',
      'female:stockings',
    ],
    bool expunged = false,
  }) => {
    'gid': gid,
    'token': '0123456789',
    'title': 'A Gallery',
    'category': category,
    'thumb': 'https://ehgt.org/thumb.jpg',
    'uploader': 'some_uploader',
    'posted': '1767225600',
    'filecount': '3',
    'rating': '4.50',
    'expunged': expunged,
    'tags': tags,
  };

  test('no preset, Custom Host detection, NSFW default, General', () {
    expect(
      sourcePresets.where(
        (preset) =>
            preset.host.contains('e-hentai') ||
            preset.host.contains('exhentai'),
      ),
      isEmpty,
    );
    expect(
      customHostSignInMethod('https://e-hentai.org/g/1/0123456789/'),
      'Website session (optional)',
    );
    expect(
      customHostSignInMethod('exhentai.org'),
      'Website session (required)',
    );
    expect(isCustomHostOnlySource('e-hentai.org'), isTrue);
    expect(isNsfwClassifiedSourceHost('https://e-hentai.org'), isTrue);
    expect(isNsfwClassifiedSourceHost('https://exhentai.org'), isTrue);
    expect(sourceCategoryForHost('e-hentai.org'), SourceCategory.general);
    expect(isEhentaiFamilyHost('https://e-hentai.org.evil.example'), isFalse);
  });

  test('metadata namespaces, artist tags, rating, pool children', () {
    final EhentaiGallery gallery = ehentaiGalleryFromMetadata(
      'https://e-hentai.org',
      metadata(),
    )!;
    expect(gallery.prohibited, isFalse);
    final Post post = gallery.toPost();
    expect(post.rating, Rating.e);
    expect(post.tags['artist'], containsAll(['some_artist', 'some_circle']));
    expect(post.tags['general'], contains('artist:some_artist'));
    expect(post.tags['general'], contains('female:stockings'));
    expect(post.tags['general'], contains('doujinshi'));
    expect(post.uploaderName, 'some_uploader');
    expect(post.pools, [123456]);
    expect(post.relationships.children, [
      ehentaiPagePostId(123456, 2),
      ehentaiPagePostId(123456, 3),
    ]);
    expect(ehentaiRating('Non-H'), Rating.s);
    expect(ehentaiRating('Manga'), Rating.e);
  });

  test('hard prohibition and ExHentai real-people exclusion', () {
    final EhentaiGallery blocked = ehentaiGalleryFromMetadata(
      'https://exhentai.org',
      metadata(tags: const ['female:lolicon']),
    )!;
    expect(blocked.prohibited, isTrue);
    final EhentaiGallery safe = ehentaiGalleryFromMetadata(
      'https://e-hentai.org',
      metadata(category: 'Non-H', tags: const ['other:child']),
    )!;
    expect(safe.prohibited, isFalse);
    for (final String category in ['Cosplay', 'Asian Porn']) {
      final EhentaiGallery real = ehentaiGalleryFromMetadata(
        'https://exhentai.org',
        metadata(category: category),
      )!;
      expect(real.prohibited, isTrue, reason: category);
    }
    final EhentaiGallery expunged = ehentaiGalleryFromMetadata(
      'https://e-hentai.org',
      metadata(expunged: true),
    )!;
    expect(expunged.prohibited, isTrue);
  });

  test('listing refs dedupe; gallery thumbs and image page parse', () {
    const String listing =
        '<a href="https://e-hentai.org/g/111/0123456789/">a</a>'
        '<a href="https://e-hentai.org/g/111/0123456789/">dup</a>'
        '<a href="https://e-hentai.org/g/222/abcdef0123/">b</a>';
    expect(ehentaiListingRefs(listing).map((ref) => ref.gid), [111, 222]);
    const String galleryHtml =
        '<a href="https://e-hentai.org/s/aaaa1111/111-1">'
        '<img src="//ehgt.org/t1.jpg"></a>'
        '<a href="/s/bbbb2222/111-2"><img src="https://ehgt.org/t2.jpg"></a>'
        '<a href="/s/cccc3333/999-1"><img src="https://ehgt.org/x.jpg"></a>';
    final Map<int, ({String? thumb, String pageUrl})> links =
        ehentaiGalleryPageLinks('https://e-hentai.org', 111, galleryHtml);
    expect(links.keys, containsAll([1, 2]));
    expect(links[1]!.thumb, 'https://ehgt.org/t1.jpg');
    expect(links[2]!.pageUrl, 'https://e-hentai.org/s/bbbb2222/111-2');
    expect(
      ehentaiImageUrlFromPage(
        '<div id="i3"><img id="img" '
        'src="//hath.network/full.jpg"></div>',
      ),
      'https://hath.network/full.jpg',
    );
    expect(ehentaiImageUrlFromPage('<p>509</p>'), isNull);
  });

  test('query translation', () {
    final EhentaiSearchQuery query = ehentaiSearchQuery(
      'artist:some_artist user:some_uploader -stockings '
      'rating:e order:score type:video english',
    );
    expect(query.kind, EhentaiQueryKind.listing);
    expect(query.searchText, contains('artist:some artist'));
    expect(query.searchText, contains('uploader:some uploader'));
    expect(query.searchText, isNot(contains('type:')));
    expect(query.excludedTags, contains('stockings'));
    expect(query.rating, 'e');
    expect(query.order, 'score');
    expect(query.mediaType, 'video');
    expect(ehentaiSearchQuery('fav:me').path, '/favorites.php');
    expect(ehentaiSearchQuery('watched:me').path, '/watched');
    expect(ehentaiSearchQuery('popular:1').path, '/popular');
    expect(ehentaiSearchQuery('id:123').kind, EhentaiQueryKind.gallery);
    expect(ehentaiSearchQuery('pool:123').gid, 123);
    expect(ehentaiSearchQuery('parent:123').kind, EhentaiQueryKind.children);
  });

  test('session readiness: manual proof, sad panda never ready', () {
    const String signed = '<a>My Home</a><a>Watched</a><a>Log Out</a>';
    expect(
      ehentaiCaptureSessionReady(
        cookies: const {'ipb_member_id': '42', 'ipb_pass_hash': 'x'},
        pageHtml: signed,
        pageUrl: 'https://e-hentai.org/',
        host: 'https://e-hentai.org',
      ),
      isTrue,
    );
    expect(
      ehentaiCaptureSessionReady(
        cookies: const {'ipb_member_id': '42', 'ipb_pass_hash': 'x'},
        pageHtml: 'sad panda',
        host: 'https://e-hentai.org',
      ),
      isFalse,
    );
    expect(
      ehentaiCaptureSessionReady(
        cookies: const {'ipb_member_id': '42', 'igneous': 'mystery'},
        pageHtml: signed,
        host: 'https://exhentai.org',
      ),
      isFalse,
    );
    expect(
      ehentaiCaptureSessionReady(
        cookies: const {'ipb_member_id': '42', 'igneous': 'real'},
        pageHtml: signed,
        host: 'https://exhentai.org',
      ),
      isTrue,
    );
    expect(
      ehentaiCaptureSessionReady(
        cookies: const {'ipb_member_id': '42', 'ipb_pass_hash': 'x'},
        pageHtml: '<input type="password"> My Home',
        host: 'https://e-hentai.org',
      ),
      isFalse,
    );
  });

  test('link parser gallery/page/uploader/search', () {
    final EhentaiLink gallery = parseEhentaiLink(
      'https://exhentai.org/g/123456/0123456789/',
    )!;
    expect(gallery.kind, 'gallery');
    expect(gallery.gid, 123456);
    final EhentaiLink page = parseEhentaiLink(
      'https://e-hentai.org/s/aaaa1111/123456-2',
    )!;
    expect(page.kind, 'page');
    expect(page.page, 2);
    expect(
      parseEhentaiLink('https://e-hentai.org/uploader/some%20user')!.username,
      'some user',
    );
    expect(
      parseEhentaiLink(
        'https://e-hentai.org/?f_search=artist%3Asome',
      )!.searchText,
      'artist:some',
    );
    expect(parseEhentaiLink('https://example.com/g/1/0123456789/'), isNull);
  });

  test('listing enriches before painting; full page only on open', () async {
    final _FakeAdapter adapter = _FakeAdapter(metadata());
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final ({List<EhentaiGallery> galleries, bool rawEmpty, int? nextCursor})
    page = await ehentaiListingPage(
      dio,
      'https://e-hentai.org',
      ehentaiSearchQuery('english'),
      page: 1,
    );
    expect(page.rawEmpty, isFalse);
    expect(page.galleries.single.gid, 123456);
    // Listing + gdata only: no image page was opened.
    expect(
      adapter.requests.where((r) => r.uri.path.startsWith('/s/')),
      isEmpty,
    );
    final List<Post> thumbs = await ehentaiPageThumbPosts(
      dio,
      page.galleries.single,
      startPage: 2,
      count: 2,
    );
    expect(thumbs.map((post) => post.preview), [
      'https://ehgt.org/t2.jpg',
      'https://ehgt.org/t3.jpg',
    ]);
    expect(
      adapter.requests.where((r) => r.uri.path.startsWith('/s/')),
      isEmpty,
    );
    final Post full = await ehentaiPageFullPost(dio, page.galleries.single, 2);
    expect(full.file, 'https://hath.network/full2.jpg');
    expect(
      adapter.requests.where((r) => r.uri.path.startsWith('/s/')).length,
      1,
    );
  });

  test('§286 heart adds/removes gallery favorite', () async {
    final List<RequestOptions> requests = [];
    final Dio dio = Dio()
      ..httpClientAdapter = _CaptureAdapter(requests, '<p>done</p>');
    final EhentaiGallery gallery = ehentaiGalleryFromMetadata(
      'https://exhentai.org',
      metadata(),
    )!;
    await ehentaiSetFavorite(dio, gallery, favorite: true);
    await ehentaiSetFavorite(dio, gallery, favorite: false);
    expect(requests, hasLength(2));
    for (final RequestOptions r in requests) {
      expect(r.uri.host, 'exhentai.org');
      expect(r.uri.path, '/gallerypopups.php');
      expect(r.uri.queryParameters['gid'], '123456');
      expect(r.uri.queryParameters['t'], '0123456789');
      expect(r.uri.queryParameters['act'], 'addfav');
      expect(r.method, 'POST');
    }
    expect((requests[0].data as Map)['favcat'], '0');
    expect((requests[1].data as Map)['favcat'], 'favdel');
    expect(gallery.toPost(isFavorited: true).isFavorited, isTrue);
    // Guest/expired session page fails honestly.
    final Dio guest = Dio()
      ..httpClientAdapter = _StaticAdapter(200, 'sad panda');
    await expectLater(
      ehentaiSetFavorite(guest, gallery, favorite: true),
      throwsA(isA<EhentaiException>()),
    );
  });

  test('§497 pool pages never repeat the cover', () async {
    // Sprite thumbs (blank.gif placeholder) parse as no
    // thumb; a lazy data-src wins over the placeholder.
    final Map<int, ({String? thumb, String pageUrl})> links =
        ehentaiGalleryPageLinks(
          'https://exhentai.org',
          777,
          '<a href="/s/aaaa/777-1"><img src="https://ehgt.org/g/blank.gif"></a>'
              '<a href="/s/bbbb/777-2">'
              '<img src="https://ehgt.org/g/blank.gif" '
              'data-src="https://ehgt.org/t2.jpg"></a>',
        );
    expect(links[1]!.thumb, isNull);
    expect(links[2]!.thumb, 'https://ehgt.org/t2.jpg');
    // Page > 1 without a thumb shows no preview, never the
    // gallery cover; page 1 keeps the cover fallback.
    final EhentaiGallery gallery = ehentaiGalleryFromMetadata(
      'https://exhentai.org',
      metadata(gid: 777),
    )!;
    expect(gallery.toPost(page: 1).preview, 'https://ehgt.org/thumb.jpg');
    expect(gallery.toPost(page: 2).preview, isNull);
    expect(gallery.toPost(page: 2).file, isNull);
    // Account HTML page size is not 40: with 2 thumbs per
    // HTML page, a 6-page window walks p=0..2 (large
    // thumbnails requested) and every page gets its thumb.
    final EhentaiGallery big = EhentaiGallery(
      host: 'https://exhentai.org',
      gid: 888,
      token: '0123456789',
      title: 'Big',
      category: 'Manga',
      thumb: 'https://ehgt.org/cover.jpg',
      uploader: 'some_uploader',
      posted: DateTime.fromMillisecondsSinceEpoch(0),
      fileCount: 6,
      ratingValue: 4,
      tags: const {
        'artist': ['some artist'],
      },
      expunged: false,
    );
    final List<RequestOptions> requests = [];
    final Dio dio = Dio()
      ..httpClientAdapter = _PagedGalleryAdapter(requests, perHtmlPage: 2);
    final List<Post> thumbs = await ehentaiPageThumbPosts(
      dio,
      big,
      startPage: 1,
      count: 6,
    );
    expect(thumbs.map((post) => post.preview), [
      for (int page = 1; page <= 6; page++) 'https://ehgt.org/t$page.jpg',
    ]);
    expect(
      requests.map((r) => r.uri.queryParameters['inline_set']),
      everyElement('ts_l'),
    );
    expect(requests.map((r) => r.uri.queryParameters['p'] ?? '0').toSet(), {
      '0',
      '1',
      '2',
    });
    // Children (pages 2..n, the parent:<gid> route) are
    // distinct pages too, never the cover repeated.
    final List<Post> children = await ehentaiPageThumbPosts(
      dio,
      big,
      startPage: 2,
      count: 5,
    );
    expect(children.map((post) => post.preview), [
      for (int page = 2; page <= 6; page++) 'https://ehgt.org/t$page.jpg',
    ]);
    expect(children.map((post) => post.preview).toSet(), hasLength(5));
    expect(children.any((post) => post.preview == big.thumb), isFalse);
    // Full page deep in the gallery resolves through the
    // same adaptive window, not the 40-per-page estimate.
    final Post full = await ehentaiPageFullPost(dio, big, 5);
    expect(full.file, 'https://hath.network/full5.jpg');
    expect(full.preview, 'https://ehgt.org/t5.jpg');
  });

  test('§528 blank pool page retries without reopening', () async {
    // First gallery HTML answer is sprite thumbs (blank.gif,
    // no usable thumb for page 2 — the blank pool page);
    // the automatic re-read gets real thumbs, same open.
    final EhentaiGallery gallery = EhentaiGallery(
      host: 'https://e-hentai.org',
      gid: 999001,
      token: '0123456789',
      title: 'Flaky',
      category: 'Manga',
      thumb: 'https://ehgt.org/cover.jpg',
      uploader: 'some_uploader',
      posted: DateTime.fromMillisecondsSinceEpoch(0),
      fileCount: 3,
      ratingValue: 4,
      tags: const {
        'artist': ['some artist'],
      },
      expunged: false,
    );
    final List<RequestOptions> requests = [];
    final Dio dio = Dio()
      ..httpClientAdapter = _FlakyGalleryAdapter(requests, gid: 999001);
    final List<Post> thumbs = await ehentaiPageThumbPosts(
      dio,
      gallery,
      startPage: 1,
      count: 3,
    );
    expect(thumbs.map((post) => post.preview), [
      'https://ehgt.org/t1.jpg',
      'https://ehgt.org/t2.jpg',
      'https://ehgt.org/t3.jpg',
    ]);
    expect(requests.length, greaterThan(1));
    // Transient HTTP failure on the gallery HTML also
    // retries in place instead of an empty pool.
    final EhentaiGallery gallery2 = EhentaiGallery(
      host: 'https://e-hentai.org',
      gid: 999002,
      token: '0123456789',
      title: 'Flaky 2',
      category: 'Manga',
      thumb: 'https://ehgt.org/cover.jpg',
      uploader: 'some_uploader',
      posted: DateTime.fromMillisecondsSinceEpoch(0),
      fileCount: 2,
      ratingValue: 4,
      tags: const {
        'artist': ['some artist'],
      },
      expunged: false,
    );
    final Dio dio2 = Dio()
      ..httpClientAdapter = _FlakyGalleryAdapter(
        <RequestOptions>[],
        gid: 999002,
        failFirst: true,
      );
    final List<Post> thumbs2 = await ehentaiPageThumbPosts(
      dio2,
      gallery2,
      startPage: 1,
      count: 2,
    );
    expect(thumbs2.map((post) => post.preview), [
      'https://ehgt.org/t1.jpg',
      'https://ehgt.org/t2.jpg',
    ]);
  });

  test('§530 ExHentai blank pool page retries on exhentai', () async {
    // Same flaky sprite answer as §528, but on ExHentai:
    // the gallery HTML, image page and media referer must
    // all stay on exhentai.org (the session host), never
    // fall back to e-hentai.org.
    final EhentaiGallery gallery = EhentaiGallery(
      host: 'https://exhentai.org',
      gid: 999530,
      token: '0123456789',
      title: 'Flaky EX',
      category: 'Manga',
      thumb: 'https://ehgt.org/ex530-cover.jpg',
      uploader: 'some_uploader',
      posted: DateTime.fromMillisecondsSinceEpoch(0),
      fileCount: 3,
      ratingValue: 4,
      tags: const {
        'artist': ['some artist'],
      },
      expunged: false,
    );
    final List<RequestOptions> requests = [];
    final Dio dio = Dio()
      ..httpClientAdapter = _FlakyGalleryAdapter(requests, gid: 999530);
    final List<Post> thumbs = await ehentaiPageThumbPosts(
      dio,
      gallery,
      startPage: 1,
      count: 3,
    );
    expect(thumbs.map((post) => post.preview), [
      'https://ehgt.org/t1.jpg',
      'https://ehgt.org/t2.jpg',
      'https://ehgt.org/t3.jpg',
    ]);
    expect(requests.length, greaterThan(1));
    expect(requests.map((r) => r.uri.host), everyElement('exhentai.org'));
    for (final Post post in thumbs) {
      expect(post.sources.single, startsWith('https://exhentai.org/g/'));
      expect(mediaHttpHeaders(post.preview!)?['Referer'], post.sources.single);
    }
    final Post full = await ehentaiPageFullPost(dio, gallery, 2);
    expect(full.file, 'https://hath.network/full2.jpg');
    expect(requests.last.uri.host, 'exhentai.org');
    expect(requests.last.uri.path, startsWith('/s/'));
    expect(mediaHttpHeaders(full.file!)?['Referer'], gallery.url);
  });

  test('§554 sprite thumbs crop, no slow re-reads', () async {
    // Normal-size thumbs (no large-thumb perk): one sheet,
    // each page a CSS background crop + blank.gif. The
    // crop must parse as the page thumb — discarding it
    // left broken icons and §528 re-read delays.
    const String spriteHtml =
        '<div class="gdtm"><div style="width:100px;height:144px;'
        'background:transparent url(https://ehgt.org/sheet.jpg) '
        '-0px -0px no-repeat"><a href="/s/aaaa/555001-1">'
        '<img src="https://ehgt.org/g/blank.gif"></a></div></div>'
        '<div class="gdtm"><div style="width:100px;height:144px;'
        'background:transparent url(https://ehgt.org/sheet.jpg) '
        '-100px -0px no-repeat"><a href="/s/bbbb/555001-2">'
        '<img src="https://ehgt.org/g/blank.gif"></a></div></div>';
    final Map<int, ({String? thumb, String pageUrl})> links =
        ehentaiGalleryPageLinks('https://e-hentai.org', 555001, spriteHtml);
    expect(links[1]!.thumb, 'https://ehgt.org/sheet.jpg#ehcrop=0-0-100-144');
    expect(links[2]!.thumb, 'https://ehgt.org/sheet.jpg#ehcrop=100-0-100-144');
    expect(mediaSpriteCrop(links[2]!.thumb)?.x, 100);
    expect(
      mediaUrlWithoutSpriteCrop(links[2]!.thumb!),
      'https://ehgt.org/sheet.jpg',
    );
    // Window read: sprite thumbs are complete, so no
    // §528 re-read rounds delay the pool.
    final EhentaiGallery gallery = EhentaiGallery(
      host: 'https://e-hentai.org',
      gid: 555001,
      token: '0123456789',
      title: 'Sprite',
      category: 'Manga',
      thumb: 'https://ehgt.org/cover.jpg',
      uploader: 'some_uploader',
      posted: DateTime.fromMillisecondsSinceEpoch(0),
      fileCount: 2,
      ratingValue: 4,
      tags: const {
        'artist': ['some artist'],
      },
      expunged: false,
    );
    final List<RequestOptions> requests = [];
    final Dio dio = Dio()
      ..httpClientAdapter = _StaticAdapter(200, spriteHtml, requests);
    final List<Post> thumbs = await ehentaiPageThumbPosts(
      dio,
      gallery,
      startPage: 1,
      count: 2,
    );
    expect(requests.length, 1);
    expect(thumbs[1].preview, contains('#ehcrop=100-0-100-144'));
    expect(thumbs[1].sample, thumbs[1].preview);
    // The sheet crop is never the page file; real aspect.
    expect(thumbs[1].file, isNull);
    expect(thumbs[1].width, 100);
    expect(thumbs[1].height, 144);
  });

  test('§554 title entities decoded; redirected gid pages', () {
    final EhentaiGallery gallery = ehentaiGalleryFromMetadata(
      'https://exhentai.org',
      metadata(gid: 4319496)
        ..['title'] = 'Legoshi &amp; Haru &#039;story&#039;',
    )!;
    expect(gallery.title, "Legoshi & Haru 'story'");
    expect(gallery.toPost().description, gallery.title);
    // Gallery replaced by a newer version: HTML page links
    // carry the new gid; they are the pool pages, not
    // "page unavailable".
    final Map<int, ({String? thumb, String pageUrl})>
    links = ehentaiGalleryPageLinks(
      'https://exhentai.org',
      4319496,
      '<a href="/s/aaaa/4319999-1"><img src="https://ehgt.org/t1.jpg"></a>'
          '<a href="/s/bbbb/4319999-2"><img src="https://ehgt.org/t2.jpg"></a>',
    );
    expect(links.keys, containsAll([1, 2]));
    expect(links[2]!.pageUrl, 'https://exhentai.org/s/bbbb/4319999-2');
  });

  test('§554 missing page link keeps pool complete', () async {
    final EhentaiGallery gallery = EhentaiGallery(
      host: 'https://exhentai.org',
      gid: 4319504,
      token: '0123456789',
      title: 'Incomplete',
      category: 'Manga',
      thumb: 'https://ehgt.org/cover.jpg',
      uploader: 'some_uploader',
      posted: DateTime.fromMillisecondsSinceEpoch(0),
      fileCount: 3,
      ratingValue: 4,
      tags: const {
        'artist': ['some artist'],
      },
      expunged: false,
    );
    const String html =
        '<a href="/s/aaaa/4319504-1"><img src="https://ehgt.org/t1.jpg"></a>'
        '<a href="/s/cccc/4319504-3"><img src="https://ehgt.org/t3.jpg"></a>';
    final Dio dio = Dio()..httpClientAdapter = _StaticAdapter(200, html);
    final List<Post> thumbs = await ehentaiPageThumbPosts(
      dio,
      gallery,
      startPage: 1,
      count: 3,
    );
    expect(thumbs.length, 3);
    expect(thumbs.map((post) => post.preview), [
      'https://ehgt.org/t1.jpg',
      isNull,
      'https://ehgt.org/t3.jpg',
    ]);
    expect(thumbs.map((post) => post.id), gallery.pagePostIds);
  });

  test('509, challenge and sad panda are honest errors', () async {
    for (final (int status, String body, String needle) in [
      (509, 'bandwidth', 'Image limit'),
      (200, 'Just a moment...', 'bot check'),
      (200, 'sad panda', 'approved account'),
    ]) {
      final Dio dio = Dio()..httpClientAdapter = _StaticAdapter(status, body);
      await expectLater(
        ehentaiHtmlGet(dio, 'https://exhentai.org/'),
        throwsA(
          isA<EhentaiException>().having(
            (error) => error.message,
            'message',
            contains(needle),
          ),
        ),
      );
    }
  });
}

/// Gallery HTML with [perHtmlPage] thumbs per `?p=N` page
/// (§497: the account setting, not always 40).
class _PagedGalleryAdapter implements HttpClientAdapter {
  _PagedGalleryAdapter(this.requests, {required this.perHtmlPage});

  final List<RequestOptions> requests;
  final int perHtmlPage;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final String path = options.uri.path;
    if (path.startsWith('/s/')) {
      final String page = path.split('-').last;
      return ResponseBody.fromString(
        '<img id="img" src="https://hath.network/full$page.jpg">',
        200,
      );
    }
    final int htmlPage =
        int.tryParse(options.uri.queryParameters['p'] ?? '0') ?? 0;
    final int first = htmlPage * perHtmlPage + 1;
    return ResponseBody.fromString(
      [
        for (int page = first; page < first + perHtmlPage; page++)
          '<a href="/s/aaaa$page/888-$page">'
              '<img src="https://ehgt.org/t$page.jpg"></a>',
      ].join(),
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}

/// §528: first gallery HTML answer is flaky — sprite
/// blank.gif thumbs, or an HTTP 500 with [failFirst] — and
/// later answers carry real thumbs.
class _FlakyGalleryAdapter implements HttpClientAdapter {
  _FlakyGalleryAdapter(
    this.requests, {
    required this.gid,
    this.failFirst = false,
  });

  final List<RequestOptions> requests;
  final int gid;
  final bool failFirst;
  int _calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.uri.path.startsWith('/s/')) {
      final String page = options.uri.path.split('-').last;
      return ResponseBody.fromString(
        '<img id="img" src="https://hath.network/full$page.jpg">',
        200,
      );
    }
    _calls++;
    if (_calls == 1 && failFirst) {
      return ResponseBody.fromString('server error', 500);
    }
    final bool sprite = _calls == 1;
    return ResponseBody.fromString(
      [
        for (int page = 1; page <= 3; page++)
          '<a href="/s/aaaa$page/$gid-$page">'
              '<img src="${sprite && page > 1 ? 'https://ehgt.org/g/blank.gif' : 'https://ehgt.org/t$page.jpg'}"></a>',
      ].join(),
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}

class _CaptureAdapter implements HttpClientAdapter {
  _CaptureAdapter(this.requests, this.body);

  final List<RequestOptions> requests;
  final String body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(body, 200);
  }

  @override
  void close({bool force = false}) {}
}

class _StaticAdapter implements HttpClientAdapter {
  _StaticAdapter(this.status, this.body, [this.requests]);

  final int status;
  final String body;
  final List<RequestOptions>? requests;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests?.add(options);
    return ResponseBody.fromString(body, status);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.galleryMetadata);

  final Map<String, dynamic> galleryMetadata;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final String path = options.uri.path;
    if (options.uri.host == 'api.e-hentai.org') {
      return ResponseBody.fromString(
        jsonEncode({
          'gmetadata': [galleryMetadata],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (path.startsWith('/s/')) {
      return ResponseBody.fromString(
        '<img id="img" src="https://hath.network/full2.jpg">',
        200,
      );
    }
    if (path.startsWith('/g/')) {
      return ResponseBody.fromString(
        '<a href="/s/aaaa1111/123456-1">'
        '<img src="https://ehgt.org/t1.jpg"></a>'
        '<a href="/s/bbbb2222/123456-2">'
        '<img src="https://ehgt.org/t2.jpg"></a>'
        '<a href="/s/cccc3333/123456-3">'
        '<img src="https://ehgt.org/t3.jpg"></a>',
        200,
      );
    }
    return ResponseBody.fromString(
      '<a href="https://e-hentai.org/g/123456/0123456789/">g</a>',
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}
