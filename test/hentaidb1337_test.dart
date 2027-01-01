import 'dart:convert';
import 'dart:io';

import 'package:e1547/post/data/hentaidb.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1337 batch script fetches in-page pool, snippet only', () {
    final String script = hentaiDbEnrichBatchScript(['/comics/abc', '/s/xyz']);
    expect(script, contains('"/comics/abc"'));
    expect(script, contains("credentials:'include'"));
    expect(script, contains('DOMParser'));
    expect(script, contains('a[href]'));
    expect(script, contains('post(JSON.stringify'));
    // Six in-page workers, one hidden leg total.
    expect('worker()'.allMatches(script).length, greaterThanOrEqualTo(6));
  });

  test('§1337 batch parse keeps 200 snippets, drops wall/404', () {
    final String body = jsonEncode({
      'outcome': 'ok',
      'rows': [
        {
          'path': '/comics/abc',
          'status': 200,
          'html':
              '<h1>Book</h1><dl><dt>Artist</dt><dd>Someone</dd></dl>'
              '<a href="/comics?tag=Furry">Furry</a>',
        },
        {'path': '/comics/gone', 'status': 404, 'html': ''},
        {
          'path': '/comics/walled',
          'status': 200,
          'html': '<title>Just a moment...</title><div class="cf-challenge">',
        },
      ],
    });
    final Map<String, String> rows = parseHentaiDbEnrichBatch(body);
    expect(rows.keys, ['/comics/abc']);
    final HentaiDbBookMeta meta = parseHentaiDbBookMeta(
      rows['/comics/abc']!,
      '/comics/abc',
    );
    expect(meta.artist, 'Someone');
    expect(meta.tagMap['general'], contains('furry'));
  });

  test('§1337 enrich circuit-breaks Dio, one hidden batch', () {
    final String src = File('lib/post/data/hentaidb.dart').readAsStringSync();
    expect(src, contains('_hentaiDbDioWallUntil'));
    expect(src, contains('outcome=skipped-wall'));
    expect(src, contains('leg=enrich-hidden'));
    // Both faces share the transport; neither fans
    // its own Dio detail GETs anymore. §1343
    // Categories Parodies is the third caller.
    expect('_fetchEnrichHtml('.allMatches(src).length, 4);
    expect('hiddenLeg: false'.allMatches(src).length, 1);
  });
}
