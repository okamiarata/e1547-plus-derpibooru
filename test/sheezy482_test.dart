import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§482 Sheezy.Art preset', () {
    test('preset in General, never CUSTOM', () {
      final SourcePreset? preset = sourcePresetForHost('https://sheezy.art');
      expect(preset?.name, 'Sheezy.Art');
      expect(preset?.isSheezy, isTrue);
      expect(sourceCategoryForHost('sheezy.art'), SourceCategory.general);
      expect(isCustomHostOnlySource('https://sheezy.art'), isFalse);
      expect(
        identitySourceKind(
          const Identity(
            id: 1,
            host: 'https://sheezy.art',
            username: 'okami',
            headers: null,
          ),
        ),
        isNull,
      );
    });

    test('links: artwork, persona artwork, profile, search', () {
      final CustomHostLink? post = parseCustomHostLink(
        'https://sheezy.art/sphynxofvenus/gallery/strawberries',
      );
      expect(post?.kind, 'post');
      expect(post?.username, 'sphynxofvenus');
      final CustomHostLink? persona = parseCustomHostLink(
        'https://sheezy.art/huyhuy24/persona/tlk-huy/gallery/wnsbrothers',
      );
      expect(persona?.kind, 'post');
      expect(persona?.username, 'huyhuy24');
      expect(
        parseCustomHostLink('https://sheezy.art/sphynxofvenus')?.kind,
        'user',
      );
      final CustomHostLink? search = parseCustomHostLink(
        'https://sheezy.art/browse?q=%23furry+%40sphynxofvenus',
      );
      expect(search?.kind, 'search');
      expect(search?.searchTags, 'furry user:sphynxofvenus');
      expect(parseCustomHostLink('https://sheezy.art/news/some-post'), isNull);
    });

    test('search plan uses site syntax', () {
      final CustomHostSource source = customHostGallerySourceForHost(
        'sheezy.art',
      )!;
      expect(
        customHostSearchPlan(source, '').url,
        'https://sheezy.art/browse?q=%3Edate',
      );
      expect(
        customHostSearchPlan(source, 'furry user:sphynxofvenus').url,
        'https://sheezy.art/browse?q=%23furry+%40sphynxofvenus+%3Edate',
      );
      expect(
        customHostSearchPlan(source, 'rating:e order:score').url,
        contains('%21explicit'),
      );
      expect(
        customHostSearchPlan(source, 'category:audio').url,
        contains('%3Caudio%3E'),
      );
    });

    test('list cards and detail parse from HTML', () {
      final CustomHostSource source = customHostGallerySourceForHost(
        'sheezy.art',
      )!;
      const String listHtml = '''
<html><body>
<a href="/sphynxofvenus/gallery/strawberries">
  <img src="https://sheezy.art/content/thumb-strawberries.jpg"
       alt="strawberries">
</a>
<a href="/leafie/gallery/blossomheart">
  <img src="https://sheezy.art/content/thumb-blossom.jpg"
       alt="Blossomheart">
</a>
</body></html>''';
      final List<Post> posts = customHostListPageFromHtml(
        source,
        listHtml,
        pageUrl: 'https://sheezy.art/browse?q=%3Edate',
      );
      expect(posts, hasLength(2));
      expect(posts.first.uploaderName, 'sphynxofvenus');
      expect(posts.first.description, contains('strawberries'));

      const String detailHtml = '''
<html><head>
<meta property="og:title" content="strawberries by @sphynxofvenus">
<meta property="og:image"
      content="https://sheezy.art/content/strawberries.png">
<meta property="og:description" content="Pretty in pink">
</head><body><h1>strawberries</h1></body></html>''';
      final Post? detail = customHostPostFromDetailHtml(
        source,
        detailHtml,
        url: 'https://sheezy.art/sphynxofvenus/gallery/strawberries',
        listPost: posts.first,
      );
      expect(detail?.file, 'https://sheezy.art/content/strawberries.png');
      expect(detail?.uploaderName, 'sphynxofvenus');
    });

    test('§660 guest matrix: public stays, forced sign-in hides guest', () {
      // Public guest evidence: Pixiv Discovery/ranking,
      // SoFurry not proven login-forced (§659). Sheezy
      // left guest in §681 (tablet guest did not load).
      expect(sourceGuestAllowed('https://www.pixiv.net'), isTrue);
      expect(sourceGuestAllowed('https://sheezy.art'), isFalse);
      expect(sourceGuestAllowed('https://sofurry.com'), isTrue);
      expect(sourceGuestAllowed('https://deviantart.com'), isTrue);
      // Forced sign-in: no Guest option, like FurAffinity.
      expect(sourceGuestAllowed('https://furaffinity.net'), isFalse);
      expect(sourceGuestAllowed('https://rule34.xxx'), isFalse);
      expect(sourceGuestAllowed(pixivR18Host), isFalse);
      expect(sourceGuestAllowed('https://www.pawpalz.us'), isFalse);
    });

    test('§660 Tumblr/Newgrounds guest RSS parsers', () {
      expect(sourceGuestAllowed('https://www.tumblr.com'), isTrue);
      expect(sourceGuestAllowed('https://www.newgrounds.com'), isTrue);
      expect(
        tumblrBlogName(username: null, host: 'https://www.tumblr.com'),
        isNull,
      );
      expect(
        tumblrBlogName(
          username: null,
          host: 'https://www.tumblr.com',
          tags: 'user:okamiart',
        ),
        'okamiart',
      );
      final List<Post> tumblr = tumblrPostsFromRss(
        '<rss><channel><item><title>Hi</title>'
        '<link>https://okamiart.tumblr.com/post/1</link>'
        '<description>&lt;img src="https://64.media.tumblr.com/a.jpg"&gt;'
        '</description><category>furry art</category></item>'
        '</channel></rss>',
        blog: 'okamiart',
      );
      expect(tumblr.single.file, 'https://64.media.tumblr.com/a.jpg');
      expect(tumblr.single.uploaderName, 'okamiart');
      final List<Post> ng = newgroundsPostsFromRss(
        '<rss><channel><item><title>Art</title>'
        '<link>https://www.newgrounds.com/art/view/x/y</link>'
        '<enclosure url="https://art.ngfiles.com/a.jpg"/>'
        '<author>artist</author></item></channel></rss>',
      );
      expect(ng.single.file, 'https://art.ngfiles.com/a.jpg');
      expect(ng.single.sources.single, contains('newgrounds.com/art'));
    });

    test('§660 FurForge guest public home/store, no /api/', () {
      final CustomHostSource? source = customHostGallerySourceForHost(
        'furforge.com',
      );
      expect(source, isNotNull);
      expect(customHostBrowseUrl(source!), 'https://furforge.com/');
      expect(
        customHostProfileUrl(source, 'phosfur'),
        'https://furforge.com/store/phosfur/',
      );
      expect(customHostBrowseUrl(source), isNot(contains('/api/')));
    });

    test('§660 NSFW sources hide when NSFW off, no sign', () {
      expect(sourceHiddenWhenNsfwOff('https://e-hentai.org'), isTrue);
      expect(sourceHiddenWhenNsfwOff('https://exhentai.org'), isTrue);
      expect(sourceHiddenWhenNsfwOff('https://rule34.xxx'), isTrue);
      expect(sourceHiddenWhenNsfwOff('https://www.pawpalz.us'), isTrue);
      expect(sourceHiddenWhenNsfwOff('https://e926.net'), isFalse);
    });

    test('read-only sections and Multimedia music+video', () {
      expect(sourceHasProfileSection('https://sheezy.art'), isFalse);
      expect(sourceHasFavouritesSection('https://sheezy.art'), isFalse);
      expect(sourceHasFollowsSection('https://sheezy.art'), isFalse);
      expect(sourceMultimediaLabels('https://sheezy.art'), [
        'Music source',
        'Video source',
      ]);
      expect(
        multimediaGalleryTypeQuery('https://sheezy.art', music: true),
        'category:audio',
      );
      expect(
        multimediaGalleryTypeQuery('https://sheezy.art', music: false),
        'category:video',
      );
    });
  });
}
