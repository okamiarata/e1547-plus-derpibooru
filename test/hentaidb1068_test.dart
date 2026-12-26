import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1068 HentaiDB video pages are embed episode pages', () {
    for (final String url in [
      'https://hentaidb.xyz/watch/abc',
      'https://hentaidb.xyz/r34/xyz',
      'https://hentaidb.xyz/3d/qwe',
    ]) {
      expect(isEpisodePageUrl(url), isTrue, reason: url);
      expect(isEmbedPlayerUrl(url), isTrue, reason: url);
      expect(mobileNativeIntegratedUrl(url), isTrue, reason: url);
      expect(desktopIntegratedKind(url), DesktopIntegratedKind.hentaiDb);
    }
  });

  test('§1068 series/manga/direct media never join the player', () {
    for (final String url in [
      'https://hentaidb.xyz/s/abc',
      'https://hentaidb.xyz/comics/abc',
      'https://hentaidb.xyz/watch',
    ]) {
      expect(isEpisodePageUrl(url), isFalse, reason: url);
      expect(mobileNativeIntegratedUrl(url), isFalse, reason: url);
    }
    // A direct mp4 stays native media, never an embed page.
    expect(isEmbedPlayerUrl('https://hentaidb.xyz/v/1/x.mp4'), isFalse);
  });

  test('§1068 guest stream resolution shape unchanged', () {
    expect(
      hentaiDbStreamFromHtml(
        '<video src="/v/1/ep/720.mp4"></video>',
        'https://hentaidb.xyz/watch/abc',
      ),
      'https://hentaidb.xyz/v/1/ep/720.mp4',
    );
    final headers = integratedStreamHeaders(DesktopIntegratedKind.hentaiDb);
    expect(headers['Referer'], 'https://hentaidb.xyz/');
    expect(headers.containsKey('Cookie'), isFalse);
  });
}
