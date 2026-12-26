import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1046 cover variants never become reader pages', () {
    final List<Post> pages = parseComixReader(
      '<img src="https://comix.ws/images/covers/aa/bb/x@280.jpg">'
      '<img src="https://comix.ws/images/covers/aa/bb/x@560.jpg?v=2">'
      '<img src="https://comix.ws/images/covers/aa/bb/x.jpg">'
      '<img src="https://comix.ws/images/poster-x.jpg">'
      '<img src="https://comix.ws/images/cmm/46/page1.webp">'
      '<img src="https://comix.ws/images/cmm/46/page2.webp">',
      ref: const ComixRef(hid: 'abc12', slug: 'real-title'),
      chapter: '111-chapter-1',
    );
    expect(pages, hasLength(2));
    expect(pages.map((p) => p.file), [
      contains('page1.webp'),
      contains('page2.webp'),
    ]);
  });

  test('§1046 same page in size/query variants dedupes by stem', () {
    final List<Post> pages = parseComixReader(
      '<img src="https://cdn.example.test/p1@280.webp">'
      '<img src="https://cdn.example.test/p1@720.webp?v=3">'
      '<img src="https://cdn.example.test/p1.webp">'
      '<img src="https://cdn.example.test/p2-800x1200.webp">'
      '<img src="https://cdn.example.test/p2.webp">',
      ref: const ComixRef(hid: 'abc12', slug: 'real-title'),
      chapter: '111-chapter-1',
    );
    expect(pages, hasLength(2));
  });

  test('§1046 reader script lazy page wins, cover out, stem dedupe', () {
    final String script = comixDomReaderScript();
    expect(
      script.indexOf("getAttribute('data-src')"),
      lessThan(script.indexOf('img.currentSrc')),
    );
    expect(script, contains('/covers/'));
    expect(script, contains('seen[stem]'));
    expect(script, contains('pages.length > 0'));
    expect(script, contains('scrollBy'));
  });
}
