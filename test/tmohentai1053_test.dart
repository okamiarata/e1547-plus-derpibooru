import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

// §1053 (Okami 2026-12-25 21:55 CST): «Tampoco esta
// marcando el artista» — detail «no artist» while the
// site panel names AUTOR JAMES HOWARD, UPLOADED BY
// The Fox, LANGUAGE Español. Those chips carry an
// icon/flag element beside the text; plain TAGS/TYPE
// chips painted, icon chips dropped.
String _panel({List<String> tags = const ['Furry', 'Bisexual']}) =>
    '''
<main>
  <h1>[JAMES HOWARD] ALPHA - CHAPTER 3 [SPANISH]</h1>
  <section>
    <h2><i class="icon"></i> INFORMACIÓN</h2>
    <div><span><i></i> SINOPSIS</span><p>No hay descripción disponible para esta obra.</p></div>
    <div><span><i></i> TYPE</span><span class="chip">Comic</span></div>
    <div><span><i></i> TAGS</span>
      ${tags.map((t) => '<span class="chip">$t</span>').join()}
    </div>
    <div><span><i></i> AUTOR</span><span class="chip"><i class="user"></i> JAMES HOWARD</span></div>
    <div><span><i></i> UPLOADED BY</span><span class="chip"><svg><path d="M0 0"/></svg> The Fox</span></div>
    <div><span><i></i> LANGUAGE</span><span class="chip"><img src="/flags/es.png"> Español</span></div>
  </section>
  <img src="https://tmohentai.app/uploads/p1.jpg">
</main>
''';

void main() {
  test('§1053 icon chips: artist, uploader, language mark', () {
    final detail = parseTmoHentaiDetail(
      _panel(),
      'library/comic/23364/james-howard-alpha-chapter-3-spanish',
    );
    expect(detail.post.tags['artist'], ['james_howard']);
    expect(detail.post.uploaderName, 'The Fox');
    expect(detail.post.allTags, contains('espanol'));
    expect(detail.post.allTags, contains('comic'));
    expect(detail.post.allTags, contains('furry'));
    // Artist never duplicated into general.
    expect(detail.post.tags['general'], isNot(contains('james_howard')));
    expect(detail.pages, isNotEmpty);
    for (final page in detail.pages) {
      expect(page.tags['artist'], ['james_howard']);
      expect(page.uploaderName, 'The Fox');
    }
  });

  test('§1053 reader pages keep artist/uploader apart', () {
    final pages = parseTmoHentaiReaderPages(
      '<main><img src="https://tmohentai.app/uploads/p2.jpg"></main>',
      slug: 'library/comic/23364/alpha',
      title: 'Alpha',
      tags: const ['furry'],
      artist: 'james_howard',
      uploader: 'The Fox',
    );
    expect(pages.single.tags['artist'], ['james_howard']);
    expect(pages.single.uploaderName, 'The Fox');
  });

  test('§1053 loli/shota block unchanged with icon chips', () {
    for (final String blocked in ['Shota', 'Loli']) {
      final detail = parseTmoHentaiDetail(
        _panel(tags: ['Furry', blocked]),
        'library/comic/1/obra-${blocked.toLowerCase()}',
      );
      expect(detail.post.tags['artist'], ['james_howard']);
      expect(
        postIsProhibited(host: tmoHentaiBaseUrl, post: detail.post),
        isTrue,
        reason: blocked,
      );
    }
  });
}
