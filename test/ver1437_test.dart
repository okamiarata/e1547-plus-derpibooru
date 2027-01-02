import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1437 Ver sisters are partial-detail hosts in useGet', () {
    final String src = File('lib/post/data/query.dart').readAsStringSync();
    final int start = src.indexOf('bool get _isPartialDetailHost');
    final int end = src.indexOf('Query<Post> useGet', start);
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));
    final String gate = src.substring(start, end);
    // Without these, useGet serves the seeded listing
    // card from the stale window and the detail fetch
    // (tags/artist) never runs (§1395 missed this gate).
    expect(gate, contains('isVerComicsPornoHost(identity.host)'));
    expect(gate, contains('isVerMangaPornoHost(identity.host)'));
  });

  test('§1437 detail parse carries tags/artist both sisters', () {
    final comics = parseVerComicsPornoDetail('''
      <main>
        <h1>[Jizoku] New Rules (The Amazing Digital Circus)</h1>
        <button class="pp-tag">#Artist: Jizoku</button>
        <span class="pp-chip">#Furry</span>
        <div class="pp-comic-content">
          <img src="https://vercomicsporno.com/wp-content/uploads/p1.jpg">
        </div>
      </main>
    ''', 'jizoku-new-rules-the-amazing-digital-circus');
    expect(comics.post.uploaderName, 'Jizoku');
    expect(comics.post.allTags, contains('furry'));
    expect(comics.pages.first.uploaderName, 'Jizoku');

    final manga = parseVerMangaPornoDetail('''
      <main>
        <h1>Some Doujin #2</h1>
        <button class="pp-tag">#Artist: Aru</button>
        <span class="pp-chip">#Romance</span>
        <div class="pp-comic-content">
          <img src="https://vermangasporno.com/wp-content/uploads/p1.jpg">
        </div>
      </main>
    ''', 'some-doujin-2');
    expect(manga.post.uploaderName, 'Aru');
    expect(manga.post.allTags, contains('romance'));
    expect(manga.pages.first.allTags, contains('romance'));
  });
}
