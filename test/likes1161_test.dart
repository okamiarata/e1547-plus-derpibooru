import 'dart:io';

import 'package:e1547/post/data/pawpalz.dart';
import 'package:e1547/post/data/tumblr.dart';
import 'package:e1547/shared/data/itaku.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1161 hidden seed cookies parse stored jar', () {
    expect(
      hiddenSeedCookies({'Cookie': 'a=1; csrftoken=tok; b=2'}),
      {'a': '1', 'csrftoken': 'tok', 'b': '2'},
    );
    expect(hiddenSeedCookies(null), isEmpty);
  });

  test('§1161 website write headers carry csrf presence', () {
    final headers = websiteWriteHeaders(
      {'cookie': 'csrftoken=tok'},
      referer: 'https://example.com/p/1',
      origin: 'https://example.com',
    );
    expect(headers['x-csrftoken'], 'tok');
    expect(headers['X-Requested-With'], 'XMLHttpRequest');
  });

  test('§1161 Itaku like headers explicit cookie belt', () {
    final headers = itakuLikeHeaders(
      {'cookie': 'sessionid=s; csrftoken=t'},
      postId: 7,
    );
    expect(headers['Cookie'], contains('sessionid=s'));
    expect(headers['x-csrftoken'], 't');
  });

  test('§1161 Tumblr csrf variants and hidden script', () {
    expect(
      tumblrCsrfTokenFromHtml('&quot;csrfToken&quot;:&quot;abc&quot;'),
      'abc',
    );
    final script = tumblrLikeHiddenScript(
      id: '1',
      placementId: '2',
      reblogKey: 'k',
      blog: 'b',
      like: true,
    );
    expect(script, contains("/api/v2/user/like"));
    expect(script, contains('x-csrf'));
  });

  test('§1161 PawPalz hidden script and headers', () {
    final script = pawpalzLikeHiddenScript(
      type: 'post',
      itemId: 3,
      like: true,
    );
    expect(script, contains('is_liked'));
    expect(pawpalzApiHeaders(null)['Origin'], 'https://www.pawpalz.us');
  });

  test('§1161 desktop hidden seeds headless Linux', () {
    final source = File(
      'lib/post/data/philomena_desktop.dart',
    ).readAsStringSync();
    expect(source, contains('_navigateAndRunHeadless'));
    expect(source, contains('seeded'));
    expect(source, contains('headless: true'));
  });
}
