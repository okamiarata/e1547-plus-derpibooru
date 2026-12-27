import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1106 Manga covers/pages carry own Referer + browser UA, no cookie',
      () {
    for (final String url in [
      'https://hentaidb.xyz/cm/n1/001.webp',
      'https://hentaidb.xyz/i/320/cm/n1/001.webp',
      'https://www.hentaidb.xyz/cm/n1/002.webp',
    ]) {
      final Map<String, String>? headers = mediaHttpHeaders(url);
      expect(headers?['Referer'], 'https://hentaidb.xyz/', reason: url);
      expect(headers?['User-Agent'], contains('Mozilla/5.0'), reason: url);
      expect(headers?.containsKey('Cookie'), isFalse, reason: url);
    }
  });

  test('§1106 Streaming poster same shape; other hosts untouched', () {
    final Map<String, String>? poster = mediaHttpHeaders(
      'https://hentaidb.xyz/i/poster.jpg',
    );
    expect(poster?['Referer'], 'https://hentaidb.xyz/');
    expect(poster?['User-Agent'], contains('Mozilla/5.0'));
    expect(mediaHttpHeaders('https://example.com/w.jpg'), isNull);
    expect(
      mediaHttpHeaders('https://nothentaidb.xyz/cm/n1/001.webp'),
      isNull,
    );
  });
}
