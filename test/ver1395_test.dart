import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1395 Ver listing card is partial, detail/page are not', () {
    final List<Post> list = parseVerComicsPornoList('''
      <article class="pp-card">
        <a href="https://vercomicsporno.com/lummh-the-bad-girl-the-bad-guys">
          <img src="https://vercomicsporno.com/wp-content/uploads/cover.jpg">
          <h3 class="pp-card-title">[Lummh] The Bad Girl (The Bad Guys)</h3>
        </a>
      </article>
    ''');
    expect(list.single.allTags, isEmpty);
    expect(isVerPartialPost(list.single), isTrue);

    final detail = parseVerComicsPornoDetail('''
      <main>
        <h1>[Lummh] The Bad Girl (The Bad Guys)</h1>
        <a href="https://vercomicsporno.com/autor/lummh">Lummh</a>
        <button class="pp-tag">#Artist: Lummh</button>
        <span class="pp-chip">#Furry</span>
        <a href="https://vercomicsporno.com/etiqueta/wolf-boy/">#Wolf Boy</a>
        <div class="pp-comic-content">
          <img src="https://vercomicsporno.com/wp-content/uploads/p1.jpg">
          <img src="https://vercomicsporno.com/wp-content/uploads/p2.jpg">
        </div>
      </main>
    ''', 'lummh-the-bad-girl-the-bad-guys');
    expect(detail.post.uploaderName, 'Lummh');
    expect(detail.post.allTags, containsAll(['furry', 'wolf_boy']));
    expect(detail.pages.first.allTags, contains('furry'));
    expect(isVerPartialPost(detail.post), isFalse);
    expect(isVerPartialPost(detail.pages.first), isFalse);

    // Listing partial re-seen never overwrites detail.
    parseVerComicsPornoList('''
      <article class="pp-card">
        <a href="https://vercomicsporno.com/lummh-the-bad-girl-the-bad-guys">
          <img src="https://vercomicsporno.com/wp-content/uploads/cover.jpg">
          <h3 class="pp-card-title">[Lummh] The Bad Girl (The Bad Guys)</h3>
        </a>
      </article>
    ''');
    expect(
      verComicsPornoKnownPost(detail.post.id)?.allTags,
      contains('furry'),
    );
  });

  test('§1395 partial gate wired in gallery/loading/query', () {
    for (final String path in [
      'lib/post/widget/detail/gallery.dart',
      'lib/post/widget/detail/loading.dart',
      'lib/post/data/query.dart',
    ]) {
      final String src = File(path).readAsStringSync();
      expect(src, contains('isVerPartialPost'), reason: path);
      expect(src, contains('isVerMangaPornoHost'), reason: path);
    }
  });
}
