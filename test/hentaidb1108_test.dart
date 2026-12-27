import 'dart:io';

import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const StreamingSource hentaiDb = StreamingSource(
    name: 'HentaiDB',
    kind: StreamingSourceKind.hentaiDb,
    baseUrl: 'https://hentaidb.xyz',
    nsfw: true,
  );

  test('§1108 Categories separates Anime H, R34 and 3D', () async {
    // Okami 2026-12-27 02:31 CST: «Se repite la home en
    // categories en vez de separar Hentai, 3D y R34».
    final List<StreamingEntry> folders = await browseStreamingDefinedSection(
      hentaiDb,
      StreamingBrowseMode.categories,
      nsfwAllowed: true,
    );
    expect(folders.map((e) => e.title), ['Anime H', 'R34', '3D']);
    expect(folders.every((e) => e.isFolder && e.nsfw), isTrue);
    expect(folders.map((e) => e.url), [
      'fluffy-hentaidb://categories/anime',
      'fluffy-hentaidb://categories/r34',
      'fluffy-hentaidb://categories/3d',
    ]);
    for (final StreamingEntry folder in folders) {
      expect(streamingIsCategoryFolderUrl(folder.url), isTrue);
    }
    // NSFW off: no folders, never the mixed Home.
    expect(
      await browseStreamingDefinedSection(
        hentaiDb,
        StreamingBrowseMode.categories,
      ),
      isEmpty,
    );
  });

  test('§1108 each kind runs only its own leg', () {
    final String client = File('lib/post/data/hentaidb.dart').readAsStringSync();
    expect(client, contains('if (!oneKind || onlyAnime) try {'));
    expect(client, contains('if (!oneKind || onlyR34) try {'));
    expect(client, contains('if (!oneKind || only3d) try {'));
    final String data = File(
      'lib/studio/data/streaming_sources.dart',
    ).readAsStringSync();
    expect(data, contains("const {'anime', 'r34', '3d'}.contains(kind)"));
    final String widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(widget, contains("'fluffy-hentaidb://categories/'"));
  });
}
