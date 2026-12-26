import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1030 rendered chapters merge deduped and sorted', () {
    const ComixRef ref = ComixRef(hid: 'abc12', slug: 'real-title');
    final detail = parseComixDetail('''
      <script id="initial-data">{"queries":{
        "[\\"manga\\",\\"detail\\",\\"abc12\\"]":{
          "hid":"abc12","title":"Real Title","synopsis":"Syn",
          "contentRating":"safe",
          "poster":{"large":"/images/covers/aa/bb/x.jpg"},
          "tags":[{"id":1,"label":"Romance"}],
          "firstChapterUrl":"/title/abc12-real-title/111-chapter-1",
          "latestChapterUrl":"/title/abc12-real-title/333-chapter-3"
        }
      }}</script>
    ''', ref);
    expect(detail.chapters, hasLength(2));
    final List<Post> chapters = mergeComixChapters(detail, ref, [
      'https://comix.ws/title/abc12-real-title/333-chapter-3',
      'https://comix.ws/title/abc12-real-title/222-chapter-2',
      'https://comix.ws/title/abc12-real-title/111-chapter-1',
      'https://comix.ws/title/other99-other/999-chapter-9',
      'https://comix.ws/title/abc12-real-title',
    ]);
    expect(chapters, hasLength(3));
    expect(chapters.map((c) => c.description), [
      'Real Title — Chapter 1',
      'Real Title — Chapter 2',
      'Real Title — Chapter 3',
    ]);
    expect(chapters.every((c) => c.rating == Rating.s), isTrue);
  });

  test('§1030 reader and chapters scripts scroll to stable bottom', () {
    final String reader = comixDomReaderScript();
    expect(reader, contains('scrollBy'));
    expect(reader, contains('stable >= 3'));
    expect(reader, isNot(contains('pages.length >= 3')));
    expect(reader, contains('/covers/'));
    final String chapters = comixDomChaptersScript();
    expect(chapters, contains('scrollBy'));
    expect(chapters, contains('stable >= 3'));
  });

  test('§1030 pool lists chapters only, no repeated title cover', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    final int start = client.indexOf('Future<List<Post>> _searchComix');
    final String body = client.substring(start, start + 1800);
    expect(body, contains('chapters only'));
    expect(body, isNot(contains('\n        title,\n')));
  });
}
