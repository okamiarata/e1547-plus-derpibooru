import 'dart:io';

import 'package:e1547/post/data/komga.dart';
import 'package:e1547/shared/data/komga.dart';
import 'package:flutter_test/flutter_test.dart';

/// §738 (Okami 2026-12-19 20:36 CST): Komga children
/// thumbs in error, Pools "1 post", hash-titled book
/// opening to "not found on your server".
void main() {
  const String base = 'https://komga.example.com';
  Map<String, dynamic> book({String title = 'Real Title'}) => {
    'id': 'BOOK1',
    'seriesId': 'SERIES1',
    'seriesTitle': 'Real Series',
    'name': title,
    'metadata': {'title': title},
    'media': {'pagesCount': 3, 'mediaType': 'application/pdf'},
    'created': '2026-01-01T00:00:00Z',
    'lastModified': '2026-01-02T00:00:00Z',
  };

  test('children preview is the real page image', () {
    final page = komgaPostFromPage(base, book(), {
      'number': 2,
      'width': 800,
      'height': 1200,
    });
    expect(page.preview, '$base/api/v1/books/BOOK1/pages/2');
    expect(page.preview, isNot(contains('/thumbnail')));
  });

  test('hash title falls back to series title', () {
    final post = komgaPostFromBook(
      base,
      book(title: '23c89dc564db5abcdef0123456789'),
    )!;
    expect(post.description, contains('Real Series'));
    expect(post.description, isNot(contains('23c89dc5')));
  });

  test('book pool registered by real id, pages as posts', () {
    final post = komgaPostFromBook(base, book())!;
    expect(post.pools!.first, komgaBookPoolId(base, 'BOOK1'));
    final ref = komgaRefForId(post.pools!.first)!;
    expect(ref.kind, 'bookPool');
    expect(ref.id, 'BOOK1');
    expect(post.relationships.children.length, 2);
    final String poolClient = File(
      'lib/pool/data/client.dart',
    ).readAsStringSync();
    expect(poolClient, contains("ref.kind == 'bookPool'"));
    expect(poolClient, contains('pageIds.length'));
  });
}
