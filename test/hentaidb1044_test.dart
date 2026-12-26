import 'dart:io';

import 'package:e1547/post/data/hentaidb.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1044 guest headers: browser agent, own referer, no cookie', () {
    final Map<String, String> html = hentaiDbGuestHeaders();
    expect(html['User-Agent'], contains('Mozilla/5.0'));
    expect(html['Referer'], 'https://hentaidb.xyz/');
    expect(
      html.keys.map((String k) => k.toLowerCase()),
      isNot(contains('cookie')),
    );
    expect(
      html.keys.map((String k) => k.toLowerCase()),
      isNot(contains('authorization')),
    );
    expect(hentaiDbGuestHeaders(api: true)['Accept'], 'application/json');
  });

  test('§1044 HAR card shape parses video face, manga never mixes', () {
    // Card shape from the §1009 HAR /3d listing.
    const String html = '''
<html><body>
<a class="ca" href="/3d/8uNiJDG4" title="Clip"><span class="cv">
<img src="/3d/p/380398.webp?v=1" alt="" width="320" height="180">
<span class="len">0:10</span></span><span class="ct">Clip</span></a>
<a class="ca" href="/watch/ISwotMI4" title="Ep 1"><span class="cv">
<img src="/v/1/x/cover.webp" alt=""></span>
<span class="ct">Ep 1</span></a>
<a class="ca" href="/comics/ejpbrQ8X" title="Book"><span class="cv">
<img src="/cm/k/001.webp" alt=""></span>
<span class="ct">Book</span></a>
<a class="ca" href="/3d/loli9" title="Loli Clip"><span class="cv">
<img src="/3d/p/1.webp" alt=""></span>
<span class="ct">Loli Clip</span></a>
</body></html>''';
    final List<HentaiDbCard> video = parseHentaiDbVideoList(html);
    expect(video.map((HentaiDbCard c) => c.path), [
      '/3d/8uNiJDG4',
      '/watch/ISwotMI4',
    ]);
    expect(video.map((HentaiDbCard c) => c.section), ['3D', 'Anime H']);
    expect(parseHentaiDbMangaList(html).single.description, 'Book');
  });

  test('§1044 headers wired into fetches and identity dio', () {
    final String source = File(
      'lib/post/data/hentaidb.dart',
    ).readAsStringSync();
    expect(source, contains('headers: hentaiDbGuestHeaders()'));
    expect(source, contains('headers: hentaiDbGuestHeaders(api: true)'));
    expect(source, contains('section=anime outcome=error'));
    expect(source, isNot(contains('hace falta un HAR sanitizado')));
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    expect(dio, contains('isHentaiDbHost(identity.host)'));
  });
}
