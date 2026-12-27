import 'package:e1547/post/data/hentaidb.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

HentaiDbCard card(String path, String section) => (
  path: path,
  title: 'Shounen ga Otona ni Natta Natsu',
  cover: 'https://hentaidb.xyz/i/cover.jpg',
  face: HentaiDbFace.video,
  section: section,
  studio: '',
  description: '',
  tags: const [],
);

void main() {
  test('§1071 series card is a folder, never playable/live', () {
    final StreamingEntry series = hentaiDbStreamingEntry(
      card('/s/wzKUftCQ', 'Anime H'),
    );
    expect(series.isFolder, isTrue);
    expect(series.isLive, isFalse);
    expect(series.url, 'https://hentaidb.xyz/s/wzKUftCQ');
    // Grouping carries the series page, not a title group
    // whose only «episode» was the series page itself.
    expect(
      streamingSeriesUrlForEpisode(StreamingSourceKind.hentaiDb, series.url),
      'https://hentaidb.xyz/s/wzKUftCQ',
    );
    final List<StreamingEntry> folders = streamingSeriesFolders(
      [series],
      kind: StreamingSourceKind.hentaiDb,
      internalPathFor: (key) => 'group:$key',
    );
    expect(folders.single.isFolder, isTrue);
    expect(folders.single.url, series.url);
  });

  test('§1071 episode/R34/3D cards stay playable, guest only', () {
    for (final (String, String) row in [
      ('/watch/abc', 'Anime H'),
      ('/r34/xyz', 'R34'),
      ('/3d/qwe', '3D'),
    ]) {
      final StreamingEntry entry = hentaiDbStreamingEntry(card(row.$1, row.$2));
      expect(entry.isFolder, isFalse, reason: row.$1);
      expect(entry.isLive, isFalse, reason: row.$1);
      expect(entry.nsfw, isTrue, reason: row.$1);
      expect(
        streamingSeriesUrlForEpisode(StreamingSourceKind.hentaiDb, entry.url),
        isNull,
        reason: row.$1,
      );
      // §1015/§1068 integrated stage unchanged.
      expect(
        desktopIntegratedKind(entry.url),
        DesktopIntegratedKind.hentaiDb,
        reason: row.$1,
      );
    }
    expect(desktopIntegratedKind('https://hentaidb.xyz/s/wzKUftCQ'), isNull);
    expect(desktopIntegratedKind('https://hentaidb.xyz/comics/abc'), isNull);
  });

  test('§1071 series meta: studio artist, info, description, tags', () {
    final meta = parseHentaiDbSeriesMeta(
      '<h1>Queen Bee</h1>'
      '<dl class="reg meta">'
      '<div><dt>Studio</dt><dd><a href="/?studio=Queen+Bee">Queen Bee</a></dd></div>'
      '<div><dt>Listed</dt><dd><span class="fig">2024</span></dd></div></dl>'
      '<meta property="og:description" '
      'content="Watch Queen Bee hentai online, 5 episodes. Synopsis here.">'
      '<a class="chip" href="/?tag=Big%20Boobs">Big Boobs</a>'
      '<a class="chip" href="/?tag=OVA">OVA</a>'
      '<script type="application/ld+json">'
      '{"@type":"TVSeries","name":"Queen Bee","numberOfEpisodes":5,'
      '"genre":["Big Boobs","Hentai"],"description":"Synopsis here."}'
      '</script>',
    );
    expect(meta.studio, 'Queen Bee');
    expect(meta.year, '2024');
    expect(meta.episodes, 5);
    expect(meta.description, contains('Queen Bee (2024) — Queen Bee'));
    expect(meta.description, contains('5 episodios'));
    expect(meta.description, contains('Synopsis here.'));
    expect(meta.tags, containsAll(['big_boobs', 'ova', 'hentai']));

    final StreamingEntry episode = hentaiDbStreamingEntry((
      path: '/watch/ep1',
      title: 'Queen Bee — Episode 1',
      cover: null,
      face: HentaiDbFace.video,
      section: 'Anime H',
      studio: meta.studio,
      description: meta.description,
      tags: meta.tags,
    ));
    expect(episode.author, 'Queen Bee');
    expect(episode.description, contains('Synopsis here.'));
    expect(episode.tags, contains('big_boobs'));
  });

  test('§1071 all folded chips are the complete tags, loli blocks', () {
    // HAR 2026-12-26: JSON-LD genre = first 12, folded
    // chips = all 33 behind «All tags». Chips win.
    final String chips = [
      for (int i = 0; i < 33; i++)
        '<a class="chip" href="/?tag=Tag$i">Tag$i</a>',
    ].join();
    final meta = parseHentaiDbSeriesMeta(
      '<h1>Series</h1>$chips'
      '<script type="application/ld+json">'
      '{"@type":"TVSeries","name":"Series",'
      '"genre":["Tag0","Tag1"]}</script>',
    );
    expect(meta.tags.length, 33);
    expect(meta.tags, contains('tag32'));

    for (final String blocked in ['Loli', 'Shota', 'Lolicon', 'Shotacon']) {
      final m = parseHentaiDbSeriesMeta(
        '<h1>Series</h1>'
        '<a class="chip" href="/?tag=$blocked">$blocked</a>',
      );
      expect(m.tags, contains(blocked.toLowerCase()));
      expect(hentaiDbMetaProhibited(m), isTrue, reason: blocked);
    }
    final clean = parseHentaiDbSeriesMeta(
      '<h1>Queen Bee</h1><a class="chip" href="/?tag=OVA">OVA</a>',
    );
    expect(hentaiDbMetaProhibited(clean), isFalse);
  });

  test('§1071 prohibited series never shows, faces never mix', () {
    final List<HentaiDbCard> cards = parseHentaiDbVideoList(
      '<a href="/s/ok1"><img src="/i/a.jpg" alt="Adult Series"></a>'
      '<a href="/s/bad1"><img src="/i/b.jpg" alt="Loli Series"></a>'
      '<a href="/comics/book1"><img src="/i/c.jpg" alt="A Book"></a>',
    );
    expect(cards.map((c) => c.path), ['/s/ok1']);
  });
}
