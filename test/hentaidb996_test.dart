import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§996 preset Manga, NSFW, guest only, no session/API key', () {
    const String host = 'https://hentaidb.xyz';
    expect(sourcePresetForHost(host)?.name, 'HentaiDB');
    expect(isHentaiDbHost(host), isTrue);
    expect(isMangaSeriesSource(host), isTrue);
    expect(isCommunityGallerySource(host), isFalse);
    expect(isNsfwClassifiedSourceHost(host), isTrue);
    expect(sourceGuestAllowed(host), isTrue);
    // New domain: no password/account/website session.
    expect(sourceWebsiteSessionOnly(host), isFalse);
    expect(sourceOffersWebSession(host), isFalse);
    expect(sourceOffersApiKeyField(host), isFalse);
    expect(isKnownNonBooruHost(host), isTrue);
  });

  test('§996 streaming preset guest only, hentai series, NSFW', () {
    final StreamingPreset preset = streamingPreset(
      StreamingSourceKind.hentaiDb,
    );
    expect(preset.name, 'HentaiDB');
    expect(preset.nsfw, isTrue);
    expect(preset.authOptions, ['none']);
    expect(streamingKindIsHentaiSeries(StreamingSourceKind.hentaiDb), isTrue);
    expect(streamingUrlIsNsfwService('https://hentaidb.xyz/watch/x'), isTrue);
    expect(streamingStatusesFor(StreamingSourceKind.hentaiDb), isNotEmpty);
  });

  test('§996 faces never mix: manga, video, unknown, prohibited', () {
    const String html = '''
      <a href="/manga/wolf-tales" title="Wolf Tales">
        <img src="https://hentaidb.xyz/covers/wolf.jpg" alt="Wolf Tales">
        120 pages
      </a>
      <a href="/watch/wolf-ova-1" title="Wolf OVA 1">
        <img src="https://hentaidb.xyz/covers/ova.jpg" alt="Wolf OVA 1">
        24:10 subtitled
      </a>
      <a href="/mystery-thing" title="Mystery">
        <img src="https://hentaidb.xyz/covers/m.jpg" alt="Mystery">
      </a>
      <a href="/manga/lolicon-tales" title="lolicon tales">
        <img src="https://hentaidb.xyz/covers/l.jpg" alt="lolicon tales">
        40 pages
      </a>
      <a href="/login" title="Login">
        <img src="https://hentaidb.xyz/covers/login.jpg" alt="Login">
      </a>
    ''';
    final List<Post> manga = parseHentaiDbMangaList(html);
    expect(manga, hasLength(1));
    expect(manga.single.description, contains('Wolf Tales'));
    expect(manga.single.rating, Rating.e);
    final List<HentaiDbCard> video = parseHentaiDbVideoList(html);
    expect(video, hasLength(1));
    expect(video.single.title, contains('Wolf OVA'));
    expect(hentaiDbFaceFor('/mystery-thing', 'Mystery'), isNull);
  });

  test('§996 manga detail pages and video stream parse', () {
    final detail = parseHentaiDbDetail('''
      <article><h1>Wolf Tales</h1>
      <a href="/tag/furry">Furry</a>
      <a href="/artist/mr-e">Mr E</a>
      <img src="https://hentaidb.xyz/pages/p1.jpg">
      <img data-src="https://hentaidb.xyz/pages/p2.jpg">
      <img src="https://hentaidb.xyz/logo.png">
      </article>
    ''', '/manga/wolf-tales');
    expect(detail.pages, hasLength(2));
    expect(detail.post.allTags, contains('furry'));
    expect(detail.post.uploaderName, 'Mr E');
    expect(
      parseHentaiDbVideoStream(
        '<a class="ab" download href="https://cdn.example.test/wolf.mp4">DL</a>',
      ),
      'https://cdn.example.test/wolf.mp4',
    );
    expect(parseHentaiDbVideoStream('<p>no stream</p>'), isNull);
  });
}
