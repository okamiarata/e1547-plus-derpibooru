import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    '§1015 HentaiDB video pages join integrated stage, manga/series not',
    () {
      for (final String url in [
        'https://hentaidb.xyz/watch/abc',
        'https://hentaidb.xyz/r34/xyz',
        'https://hentaidb.xyz/3d/qwe',
      ]) {
        expect(desktopIntegratedKind(url), DesktopIntegratedKind.hentaiDb);
        // §1068: Android joined after «Video did not
        // play» on the detail.
        expect(mobileNativeIntegratedUrl(url), isTrue);
      }
      expect(desktopIntegratedKind('https://hentaidb.xyz/s/abc'), isNull);
      expect(desktopIntegratedKind('https://hentaidb.xyz/comics/abc'), isNull);
      expect(desktopIntegratedKind('https://hentaidb.xyz/r34'), isNull);
      // References untouched.
      expect(
        desktopIntegratedKind('https://www.twitch.tv/someone'),
        DesktopIntegratedKind.twitch,
      );
    },
  );

  test('§1015 direct mp4 from page, relative resolved, none honest', () {
    expect(
      hentaiDbStreamFromHtml(
        '<video src="/v/1/furachi-1/2160-fs.mp4"></video>',
        'https://hentaidb.xyz/watch/abc',
      ),
      'https://hentaidb.xyz/v/1/furachi-1/2160-fs.mp4',
    );
    expect(
      hentaiDbStreamFromHtml(
        '<a href="https://cdn.example.com/x.mp4">Download</a>',
        'https://hentaidb.xyz/3d/qwe',
      ),
      'https://cdn.example.com/x.mp4',
    );
    expect(
      hentaiDbStreamFromHtml(
        '<p>poster only</p>',
        'https://hentaidb.xyz/r34/x',
      ),
      isNull,
    );
  });

  test('§1015 integrated headers carry site referer', () {
    final headers = integratedStreamHeaders(DesktopIntegratedKind.hentaiDb);
    expect(headers['Referer'], 'https://hentaidb.xyz/');
    expect(headers['Origin'], 'https://hentaidb.xyz');
  });
}
