import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final String client = File('lib/post/data/client.dart').readAsStringSync();

  test('§991 chapter pages resolve as one registered bundle', () {
    expect(client, contains('_toonkotsuChapterPagesCache'));
    expect(client, contains('register the whole page bundle'));
    // Plain pages register known with their real image
    // URL as preview, so the pool grid paints pages,
    // not placeholders behind the cover.
    expect(client, contains('preview: entry.url'));
    expect(client, contains('registerToonkotsuKnownPost(pagePost)'));
    // Chapter pool search uses the bundle, not byIds
    // per page (each re-ran series+chapter).
    final int start = client.indexOf('§991: one bundle');
    expect(start, greaterThan(0));
    final String section = client.substring(start, start + 700);
    expect(section, contains('_getToonkotsu'));
    expect(section, isNot(contains('byIds')));
    // Log names the bundle leg.
    expect(client, contains("'leg': 'bundle'"));
  });

  test('§991 page ext is an image ext, never the URL tail', () {
    // img…/api/page/<slug>/data/<n> has no extension;
    // split('.').last gave the whole URL tail.
    expect(
      client,
      contains("return const {'jpg', 'jpeg', 'png', 'webp', 'avif', 'gif'}"),
    );
    expect(
      toonkotsuPageImageUrl('wwzq61b2n~x~y7advbnszeyy~ch0001', 2),
      endsWith('/data/1'),
    );
  });
}
