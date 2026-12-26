import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§993 preset Manga-only, NSFW, guest+web session, no API key', () {
    const String host = 'https://vercomicsporno.com';
    expect(sourcePresetForHost(host)?.name, 'VerComicsPorno');
    expect(isVerComicsPornoHost(host), isTrue);
    expect(isMangaSeriesSource(host), isTrue);
    expect(isCommunityGallerySource(host), isFalse);
    expect(isNsfwClassifiedSourceHost(host), isTrue);
    expect(sourceGuestAllowed(host), isTrue);
    expect(sourceGuestOnly(host), isTrue); // §1042
    expect(sourceWebsiteSessionOnly(host), isFalse);
    expect(sourceOffersApiKeyField(host), isFalse);
    expect(isKnownNonBooruHost(host), isTrue);
  });

  test('§993 list parser: cards, reserved routes out, prohibited out', () {
    final List<Post> posts = parseVerComicsPornoList('''
      <a href="/wolf-tales-espanol" title="Wolf Tales">
        <img src="https://vercomicsporno.com/wp-content/uploads/wolf.jpg" alt="Wolf Tales">
      </a>
      <a href="/etiquetas/furry"><img src="https://x.test/furry.jpg"></a>
      <a href="/comic-lolicon"><img src="https://x.test/a.jpg" alt="lolicon comic"></a>
      <a href="/wolf-tales-espanol"><img src="https://x.test/dup.jpg"></a>
    ''');
    expect(posts, hasLength(1));
    expect(posts.single.rating, Rating.e);
    expect(posts.single.description, contains('Wolf Tales'));
    expect(posts.single.pools, [posts.single.id]);
  });

  test('§993 detail parser: tags, artist, pages as children', () {
    final detail = parseVerComicsPornoDetail('''
      <article><h1>Wolf Tales Español</h1>
      <a href="/etiquetas/furry">Furry</a>
      <a href="/artistas/mr-e">Mr E</a>
      <img src="https://vercomicsporno.com/wp-content/uploads/p1.jpg">
      <img data-src="https://vercomicsporno.com/wp-content/uploads/p2.jpg">
      <img src="https://vercomicsporno.com/logo.png">
      </article>
    ''', 'wolf-tales-espanol');
    expect(detail.pages, hasLength(2));
    expect(detail.post.allTags, contains('furry'));
    expect(detail.post.uploaderName, 'Mr E');
    expect(detail.post.relationships.children, [
      for (final Post p in detail.pages) p.id,
    ]);
  });

  test('§993 routes: home, tag, search, pagination distinct', () {
    expect(
      verComicsPornoListUrl('', 1),
      'https://vercomicsporno.com/sex-comixxx',
    );
    expect(
      verComicsPornoListUrl('', 2),
      'https://vercomicsporno.com/sex-comixxx/page/2/',
    );
    expect(
      verComicsPornoListUrl('tag:furry', 2),
      'https://vercomicsporno.com/tags/furry/page/2/',
    );
    expect(
      verComicsPornoListUrl('wolf tales', 1),
      'https://vercomicsporno.com/sex-comixxx/?s=wolf%20tales',
    );
  });
}
