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
