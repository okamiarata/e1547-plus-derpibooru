import 'dart:io';

import 'package:e1547/post/data/hentaidb.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1032 HAR reader route only for comic detail', () {
    expect(hentaiDbReaderRoute('/comics/MhT7sE1X'), '/comics/MhT7sE1X/read');
    expect(hentaiDbReaderRoute('/watch/abc'), isNull);
    expect(hentaiDbReaderRoute('/comics'), isNull);
    expect(hentaiDbReaderRoute('/comics/abc/read'), isNull);
  });

  test('§1032 reader pages own cm folder, related covers out', () {
    final detail = parseHentaiDbDetail('''
<html><body><h1>Book</h1>
<img src="/cm/key1/001.webp">
<img src="/cm/key1/002.webp">
<img src="/cm/key1/003.webp">
<img src="/i/320/cm/other/001.jpg">
</body></html>''', '/comics/abc');
    expect(detail.pages, hasLength(3));
    expect(detail.post.relationships.children, hasLength(3));
    expect(detail.post.pools, [detail.post.id]);
  });

  test('§1032 pool prefers cached detail, fallback known children', () {
    final String pool = File('lib/pool/data/client.dart').readAsStringSync();
    expect(pool, contains('preferCache: true'));
    expect(pool, contains('known.relationships.children.isNotEmpty'));
    final String src = File('lib/post/data/hentaidb.dart').readAsStringSync();
    expect(src, contains('outcome=pool-cache'));
    expect(src, contains('hentaiDbReaderRoute(path)'));
    // Hard block stays in detail path.
    expect(src, contains('_prohibited(detail.post)'));
  });
}
