import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

ReadingProgressEntry entry(
  String key, {
  String host = 'vercomicsporno.com',
  int furthest = 3,
  int total = 10,
  bool finished = false,
  bool nsfw = false,
}) => ReadingProgressEntry(
  key: key,
  host: host,
  title: key,
  pageId: furthest + 1,
  pageIndex: furthest,
  furthestIndex: furthest,
  total: total,
  finished: finished,
  nsfw: nsfw,
  updatedAt: DateTime(2027),
);

void main() {
  test('§1461 Continue = empezados, Readed = 100 %, solo esta fuente', () {
    final List<ReadingProgressEntry> entries = [
      entry('started'),
      entry('done', furthest: 9, finished: true),
      // Terminado pero el pool creció: vuelve a Continue (§1397).
      entry('grew', furthest: 9, total: 12, finished: true),
      entry('other', host: 'nhentai.net'),
      entry('nsfw', nsfw: true),
    ];
    List<String> keys(MangaReadingFilter f, {bool hide = false}) => [
      for (final e in mangaReadingEntries(
        entries,
        f,
        host: 'vercomicsporno.com',
        hideNsfw: hide,
      ))
        e.key,
    ];
    expect(keys(MangaReadingFilter.continueReading), [
      'started',
      'grew',
      'nsfw',
    ]);
    expect(keys(MangaReadingFilter.readed), ['done']);
    expect(keys(MangaReadingFilter.continueReading, hide: true), [
      'started',
      'grew',
    ]);
  });

  test('§1461 Manga sin tipos arriba; Gallery los conserva', () {
    final String page = File(
      'lib/post/widget/search/page.dart',
    ).readAsStringSync();
    expect(page, contains('DrawerMode.manga'));
    expect(page, contains("'Continue Reading'"));
    expect(page, contains("'Readed'"));
    // Gallery: la fila de tipos sigue completa.
    expect(page, contains('GalleryContentType.image'));
    expect(page, contains('GalleryContentType.reading'));
    for (final String fn in [
      'lib/post/widget/search/home.dart',
      'lib/post/widget/search/favs.dart',
    ]) {
      final String s = File(fn).readAsStringSync();
      expect(s, contains('MangaReadingFilterController'), reason: fn);
      expect(s, contains('MangaReadingBody'), reason: fn);
    }
  });
}
