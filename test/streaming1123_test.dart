import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1123 (Okami 2026-12-28 00:50 CST teléfono,
/// HentaiLa reproduciendo en la barra y detalle
/// «That Hanimu manga is not loaded yet» en todas
/// las fuentes Streaming): the synthetic Streaming
/// detail inherited the ambient Manga/Gallery
/// client, and the shared partial-detail gate sent
/// its synthetic id to that source's Manga loader.
/// No Streaming/Video post may fetch through
/// another source, and a stale detail/error route
/// must not stay stacked under the next episode.
Post _post({required String source}) => Post(
  id: -7,
  file: source,
  sample: null,
  preview: null,
  width: 400,
  height: 400,
  ext: 'mp4',
  size: 0,
  variants: null,
  tags: const {
    'general': ['streaming', 'video'],
  },
  uploaderId: 0,
  uploaderName: 'HentaiLa',
  createdAt: DateTime.fromMillisecondsSinceEpoch(0),
  updatedAt: null,
  score: 0,
  vote: null,
  isDeleted: false,
  rating: Rating.e,
  favCount: 0,
  isFavorited: false,
  commentCount: 0,
  description: 'Episodio',
  sources: [source],
  pools: null,
  relationships: const Relationships(
    parentId: null,
    hasChildren: false,
    hasActiveChildren: false,
    children: [],
  ),
);

void main() {
  test('§1123 detail fetch only through the post own host', () {
    final Post hentaila = _post(source: 'https://hentaila.com/ver/ep-1');
    // Ambient Hanimu Manga client never claims it.
    expect(postDetailFetchHostMatches('https://hanimu.tv', hentaila), isFalse);
    expect(postDetailFetchHostMatches('hanimu.tv', hentaila), isFalse);
    // Its own host (www-insensitive) still matches.
    expect(
      postDetailFetchHostMatches('https://hentaila.com', hentaila),
      isTrue,
    );
    expect(
      postDetailFetchHostMatches(
        'https://www.hentaila.com',
        _post(source: 'https://hentaila.com/ver/ep-1'),
      ),
      isTrue,
    );
    // No canonical source host keeps old behaviour.
    expect(
      postDetailFetchHostMatches(
        'https://hanimu.tv',
        _post(source: 'fluffy-hanimu://series/obra'),
      ),
      isTrue,
    );
  });

  test('§1123 synthetic detail never fetches, stale route replaced', () {
    final String references = File(
      'lib/studio/widget/references.dart',
    ).readAsStringSync();
    final String loading = File(
      'lib/post/widget/detail/loading.dart',
    ).readAsStringSync();
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    final String gallery = File(
      'lib/post/widget/detail/gallery.dart',
    ).readAsStringSync();
    // Gate is host-guarded for every caller.
    expect(gallery, contains('postDetailFetchHostMatches(host, post)'));
    // Synthetic Multimedia/Streaming skips the gate.
    expect(references, contains('!syntheticMultimedia &&'));
    expect(
      references.indexOf('!syntheticMultimedia &&'),
      lessThan(references.indexOf('pushPostLoadingPage(context, post.id')),
    );
    // Named routes + replacement of the stale page.
    expect(references, contains("name: 'fluffy-post-detail'"));
    expect(loading, contains("name: 'fluffy-post-detail-loading'"));
    expect(references, contains('navigator.popUntil('));
    // Origin host is the item own source.
    expect(playlist, contains('originHost: item.sourceHost'));
  });
}
