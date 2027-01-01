import 'dart:io';

import 'package:e1547/post/data/philomena_desktop.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1310 favorites live on perfil?tab=favorites (Okami URL)', () {
    expect(
      tmoHentaiFavoritesUrl,
      'https://tmohentai.app/perfil?tab=favorites',
    );
    expect(tmoHentaiListUrl('fav:me', 1), tmoHentaiFavoritesUrl);
    expect(tmoHentaiIsFavoritesUrl(tmoHentaiFavoritesUrl), isTrue);
    expect(tmoHentaiIsFavoritesUrl('https://tmohentai.app/perfil'), isFalse);
    // Read/nav scripts recognise the profile tab too.
    expect(tmoHentaiReadScript, contains('tab=favorites'));
    expect(tmoHentaiFavoritesNavScript, contains('tab=favorites'));
    final source = File('lib/post/data/tmohentai.dart').readAsStringSync();
    expect(source, isNot(contains("return '\$tmoHentaiBaseUrl/favoritos'")));
  });

  test('§1310 HAR favoritos: perfil tab cards parse, no next page', () {
    // Shape from Okami's sanitized HAR 2026-12-31
    // 14:43 CST (tmohentai-favoritos.har): GET
    // /perfil?tab=favorites 200 server-rendered,
    // pfl-manga-card cover+title anchors to the same
    // /library/<type>/<id>/<slug>, cover on
    // storage.tmohentai.app/mangas/<id>/1.webp, no
    // favorites XHR and no pagination links.
    const html = '''
<html><head><title>Perfil — TMOHentai</title>
<meta name="csrf-token" content="x"></head><body>
<a href="/logout">Salir</a>
<div class="pfl-manga-grid">
 <div class="pfl-manga-card doujinshi element-thumbnail work-panel">
  <button class="pfl-item-remove" data-manga-id="23983"
    data-status="wish" data-url="/perfil/biblioteca/23983"></button>
  <a href="/library/doujinshi/23983/obra-uno">Obra Uno</a>
  <a class="pfl-manga-card__cover-link"
     href="/library/doujinshi/23983/obra-uno">
    <img class="content-thumbnail-cover" loading="lazy"
      alt="Obra Uno"
      src="https://storage.tmohentai.app/mangas/23983/1.webp">
  </a>
 </div>
 <div class="pfl-manga-card otro element-thumbnail work-panel">
  <a href="/library/comic/23364/obra-dos">Obra Dos</a>
  <a class="pfl-manga-card__cover-link"
     href="/library/comic/23364/obra-dos">
    <img class="content-thumbnail-cover" loading="lazy"
      alt="Obra Dos"
      src="https://storage.tmohentai.app/mangas/23364/1.webp">
  </a>
 </div>
</div></body></html>''';
    final posts = parseTmoHentaiList(html);
    expect(posts, hasLength(2));
    expect(posts.first.description, 'Obra Uno');
    expect(
      posts.first.file,
      'https://storage.tmohentai.app/mangas/23983/1.webp',
    );
    expect(tmoHentaiHtmlUsable(html), isTrue);
    expect(tmoHentaiLooksLikeLogin(html), isFalse);
    expect(
      parseTmoHentaiNextPageUrl(html, tmoHentaiFavoritesUrl),
      isNull,
    );
  });

  test('§1310 readiness needs committed https doc; nav abort covers body', () {
    final probe = hiddenHeadlessReadyProbe('tmohentai.app', null);
    expect(probe, contains("location.protocol !== 'https:'"));
    expect(probe, contains("location.hostname === 'tmohentai.app'"));
    expect(probe, contains("location.hostname === 'www.tmohentai.app'"));
    expect(probe, contains('csrf-token'));
    // Script fits the runner internal 40 s bound and
    // the abort timer covers res.text().
    expect(tmoHentaiFavoritesNavScript, contains('start + 10000'));
    expect(tmoHentaiFavoritesNavScript, contains('ctrl.abort(), 12000'));
    final bodyAt = tmoHentaiFavoritesNavScript.indexOf('await res.text()');
    final clearAt = tmoHentaiFavoritesNavScript.indexOf('clearTimeout(timer)');
    expect(bodyAt, greaterThan(0));
    expect(clearAt, greaterThan(bodyAt));
  });
}
