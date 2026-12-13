import 'package:e1547/studio/widget/media_viewer.dart';
import 'package:e1547/studio/widget/pdf_viewer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§298 PDF detection routes to the in-app viewer', () {
    expect(isPdfUrl('https://example.com/doc.pdf'), isTrue);
    expect(isPdfUrl('https://example.com/DOC.PDF?dl=1'), isTrue);
    expect(isPdfUrl('https://example.com/doc.pdfx'), isFalse);
    expect(isPdfUrl('https://example.com/page?file=doc.pdf'), isFalse);
    expect(isPdfUrl('not a url'), isFalse);
    expect(isPdfPath('/data/books/comic.PDF'), isTrue);
    expect(isPdfPath('/data/books/comic.epub'), isFalse);
    expect(isPdfPath('comic.pdf?x=1'), isTrue);
    // PDF left the external-only set; Flash/3D stay external.
    expect(isExternalOnlyUrl('https://example.com/doc.pdf'), isFalse);
    expect(isExternalOnlyUrl('https://example.com/movie.swf'), isTrue);
    expect(isExternalOnlyUrl('https://example.com/model.glb'), isTrue);
  });

  test('§298 last-page key is stable and source-specific', () {
    expect(pdfLastPageKey('/data/a.pdf'), pdfLastPageKey('/data/a.pdf'));
    expect(pdfLastPageKey('/data/a.pdf'), isNot(pdfLastPageKey('/data/b.pdf')));
    expect(pdfLastPageKey('/data/a.pdf'), startsWith('pdfLastPage.'));
  });
}
