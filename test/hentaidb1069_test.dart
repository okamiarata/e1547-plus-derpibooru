import 'dart:io';

import 'package:e1547/post/data/hentaidb.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1069 manga API shapes parse, faces never mix', () {
    // HAR shape still parses.
    final har = parseHentaiDbApiCards(
      '{"rows":[{"t":"Book A","h":"/comics/a","c":"/i/a.jpg"}]}',
      section: 'Comics',
    );
    expect(har.single.path, '/comics/a');
    expect(har.single.face, HentaiDbFace.manga);
    // Bare list + long field spellings + full URL.
    final alt = parseHentaiDbApiCards(
      '[{"title":"Book B","url":"https://hentaidb.xyz/comics/b",'
      '"cover":"/i/b.jpg"}]',
      section: 'Comics',
    );
    expect(alt.single.path, '/comics/b');
    // Id-only row builds the book route; video route
    // never enters the manga face and vice versa.
    final mixed = parseHentaiDbApiCards(
      '{"data":[{"name":"Book C","id":7},'
      '{"t":"Ep","h":"/watch/e"}]}',
      section: 'Comics',
    );
    expect(mixed.map((c) => c.path), ['/comics/7']);
    final video = parseHentaiDbApiCards(
      '{"rows":[{"t":"Book","h":"/comics/a","v":1},'
      '{"t":"Clip","h":"/r34/x","v":1}]}',
      section: 'R34',
    );
    expect(video.map((c) => c.path), ['/r34/x']);
  });

  test('§1069 hidden legs: comics marker + home standing', () {
    final web = File('lib/post/data/furaffinity_web.dart').readAsStringSync();
    // readDocument + fetchJson both treat a solved
    // /comics page as content past the challenge poll.
    expect("html.indexOf('/comics/')".allMatches(web).length, 2);
    final db = File('lib/post/data/hentaidb.dart').readAsStringSync();
    expect(db, contains("'\$hentaiDbBaseUrl/comics', '\$hentaiDbBaseUrl/'"));
    expect(db, contains('outcome=plain-retry'));
    // Guest only: no cookie/session/API key offered.
    expect(db, isNot(contains("'Cookie'")));
  });

  test('§1069 prohibited manga row never shows', () {
    final cards = parseHentaiDbApiCards(
      '{"rows":[{"t":"loli book","h":"/comics/x"},'
      '{"t":"Fine Book","h":"/comics/y"}]}',
      section: 'Comics',
    );
    expect(cards.map((c) => c.path), ['/comics/y']);
  });
}
