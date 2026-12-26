import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1065 detail gate wired on every entry surface', () {
    // The grid tap gate §1050 missed: PostDetailGallery
    // itemBuilder asks postNeedsDetailFetch before
    // painting the seeded card as detail.
    final String gallery = File(
      'lib/post/widget/detail/gallery.dart',
    ).readAsStringSync();
    expect(
      gallery,
      contains('(isNhentaiHost(host) && isNhentaiPartialPost(post))'),
    );
    // No-params surfaces (Status/Following/Random).
    final String tile = File(
      'lib/post/widget/search/widget/tile.dart',
    ).readAsStringSync();
    expect(tile, contains('postNeedsDetailFetch(client, post)'));
    expect(tile, contains('PostLoadingPage(post.id)'));
    // Resolved/reference entry.
    final String references = File(
      'lib/studio/widget/references.dart',
    ).readAsStringSync();
    expect(references, contains('postNeedsDetailFetch(client, post)'));
  });

  test('§1065 live-shape detail: tags by type and artist', () {
    // Shape verified live 2026-12-25 guest on gallery
    // 604745 (Okami capture): 26 tags, artist kizaki,
    // group volvox, parody/character present.
    final detail = parseNhentaiDetail({
      'id': 604745,
      'title': {'english': '[VOLVOX (Kizaki)] Horse Bride'},
      'cover': {'path': 'galleries/3595575/cover.webp', 'width': 350},
      'thumbnail': {'path': 'galleries/3595575/thumb.webp', 'width': 250},
      'num_favorites': 4546,
      'tags': [
        {'type': 'category', 'name': 'doujinshi'},
        {'type': 'language', 'name': 'english'},
        {'type': 'tag', 'name': 'big breasts'},
        {'type': 'parody', 'name': 'dragon quest v'},
        {'type': 'character', 'name': 'bianca whitaker'},
        {'type': 'group', 'name': 'volvox'},
        {'type': 'artist', 'name': 'kizaki'},
      ],
      'pages': [
        {'number': 1, 'path': 'galleries/3595575/1.webp'},
      ],
    });
    expect(isNhentaiPartialPost(detail.post), isFalse);
    expect(detail.post.tags['artist'], ['kizaki']);
    expect(detail.post.uploaderName, 'kizaki');
    expect(detail.post.tags['contributor'], ['volvox']);
    expect(detail.post.tags['copyright'], ['dragon_quest_v']);
    expect(detail.post.tags['character'], ['bianca_whitaker']);
    expect(detail.pages.single.uploaderName, 'kizaki');
  });

  test('§1065 prohibited detail still blocked, never partial-painted', () {
    final detail = parseNhentaiDetail({
      'id': 1,
      'title': {'english': 'x'},
      'tags': [
        {'type': 'tag', 'name': 'lolicon'},
      ],
      'pages': [
        {'number': 1, 'path': 'galleries/1/1.webp'},
      ],
    });
    expect(postIsProhibited(host: nhentaiBaseUrl, post: detail.post), isTrue);
    expect(nhentaiCachedDetail(1), isNull);
    expect(nhentaiListRoute('tag:lolicon', 1), isNull);
  });
}
