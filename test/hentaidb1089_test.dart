import 'dart:io';

import 'package:e1547/post/data/hentaidb.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1089 solved detail with challenge script is not a wall', () {
    const String solved = '''
<html><head><title>Book</title>
<script src="/cdn-cgi/challenge-platform/scripts/jsd/main.js"></script>
</head><body><h1>Book</h1>
<img src="/cm/n111/001.webp">
<a href="/comics/other">Other</a>
<div class="cf-challenge"></div>
</body></html>''';
    expect(hentaiDbLooksLikeWall(solved), isFalse);
    expect(
      hentaiDbLooksLikeWall(
        '<html><head><title>Just a moment...</title></head>'
        '<body><div class="cf-challenge"></div></body></html>',
      ),
      isTrue,
    );
  });

  test('§1089 enrichment never occupies hidden queue, detail does', () {
    final String src = File('lib/post/data/hentaidb.dart').readAsStringSync();
    // §1337 supersedes the count: enrichment Dio is
    // one shared circuit-broken transport plus ONE
    // hidden batch, never 60 queued legs.
    expect('hiddenLeg: false'.allMatches(src).length, 1);
    expect(src, contains('leg=enrich-hidden'));
    expect(src, contains('bool hiddenLeg = true'));
    // Detail + reader keep the default hidden leg.
    final String detail = src.substring(src.indexOf('hentaiDbDetail('));
    expect(detail, isNot(contains('hiddenLeg: false')));
  });
}
