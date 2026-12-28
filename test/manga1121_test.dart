import 'dart:io';

import 'package:e1547/post/data/manga_local_status.dart';
import 'package:e1547/post/data/mangadex.dart';
import 'package:e1547/post/data/post.dart';
import 'package:e1547/shared/data/hosts.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1121 (Okami 2026-12-28 00:27 CST, phone build
/// §1098-§1119): Updates and Status said MangaDex
/// while Hanimu was the selected Manga source. Shared
/// Manga pages defaulted their copy and empty load to
/// MangaDex outside MangaDex/ToonKotsu. Now copy names
/// the selected source and status is local per host,
/// with no faked account sync.
Post _post(int id, String title) => Post(
  id: id,
  file: 'https://hanimu.tv/cover.jpg',
  sample: null,
  preview: null,
  width: 0,
  height: 0,
  ext: 'jpg',
  size: 0,
  variants: null,
  tags: const {},
  uploaderId: 0,
  uploaderName: null,
  createdAt: DateTime.fromMillisecondsSinceEpoch(0),
  updatedAt: null,
  score: 0,
  vote: null,
  isDeleted: false,
  rating: Rating.e,
  favCount: 0,
  isFavorited: false,
  commentCount: 0,
  description: title,
  sources: const ['https://hanimu.tv/manga/x'],
  pools: [id],
  relationships: const Relationships(
    parentId: null,
    hasChildren: true,
    hasActiveChildren: true,
    children: [],
  ),
);

void main() {
  test('display name is the selected source, never MangaDex by default', () {
    expect(mangaSourceDisplayName('https://hanimu.tv'), 'Hanimu');
    expect(mangaSourceDisplayName('https://mangadex.org'), 'MangaDex');
    expect(mangaSourceDisplayName('https://nhentai.net'), 'nhentai');
    expect(mangaSourceDisplayName('https://example.org'), 'example.org');
    expect(isLocalMangaStatusHost('https://hanimu.tv'), isTrue);
    expect(isLocalMangaStatusHost('https://mangadex.org'), isFalse);
    expect(isLocalMangaStatusHost('https://toonkotsu.com'), isFalse);
  });

  test('local rows are keyed by host and status, title intact', () {
    List<String> rows = mangaLocalStatusRowsWith(
      const [],
      host: 'https://hanimu.tv',
      post: _post(7, 'A | B'),
      status: MangaLibraryStatus.reading,
    );
    rows = mangaLocalStatusRowsWith(
      rows,
      host: 'https://nhentai.net',
      post: _post(7, 'Other'),
      status: MangaLibraryStatus.completed,
    );
    final List<MangaLocalStatusRow> hanimu = mangaLocalStatusRowsFor(
      rows,
      host: 'https://hanimu.tv',
      status: MangaLibraryStatus.reading,
    );
    expect(hanimu, hasLength(1));
    expect(hanimu.single.title, 'A | B');
    expect(
      mangaLocalStatusRowsFor(
        rows,
        host: 'https://hanimu.tv',
        status: MangaLibraryStatus.completed,
      ),
      isEmpty,
    );
    // Moving the same manga replaces its row, no dupes.
    rows = mangaLocalStatusRowsWith(
      rows,
      host: 'https://hanimu.tv',
      post: _post(7, 'A | B'),
      status: MangaLibraryStatus.dropped,
    );
    expect(
      mangaLocalStatusRowsFor(rows, host: 'https://hanimu.tv'),
      hasLength(1),
    );
  });

  test('shared pages name the selected source outside MangaDex', () {
    final String status = File(
      'lib/pool/widget/manga_status.dart',
    ).readAsStringSync();
    final String updates = File(
      'lib/pool/widget/manga_following.dart',
    ).readAsStringSync();
    expect(status, isNot(contains('Open MangaDex to see')));
    expect(status, contains('mangaSourceDisplayName(client.identity.host)'));
    expect(status, contains('mangaLocalStatusRowsFor'));
    expect(updates, contains('mangaSourceDisplayName(client.identity.host)'));
    expect(updates, contains('no verified updates feed yet'));
    // MangaDex keeps its real copy only behind its gate.
    expect(updates, contains('manga you follow on MangaDex'));
  });
}
