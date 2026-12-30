import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1196 (Okami 2026-12-30 12:19 CST, PC build
/// §1162–§1189): «Home y Hot dan lo mismo» — order: was
/// accepted and dropped, Hot fell to the frontpage.
void main() {
  test('hot orders route to popular, newest does not', () {
    expect(weasylOrderIsHot('order:score'), isTrue);
    expect(weasylOrderIsHot('order:hot'), isTrue);
    expect(weasylOrderIsHot('order:favcount'), isTrue);
    expect(weasylOrderIsHot('order:id'), isFalse);
    expect(weasylOrderIsHot('order:created_at'), isFalse);
  });

  test('popular page usable only with submission ids', () {
    expect(
      weasylPopularHtmlUsable(
        '<a href="/~artist/submissions/123/x">x</a>'
        '<a href="/popular?nextid=99">Next</a>',
      ),
      isTrue,
    );
    expect(weasylPopularHtmlUsable('<p>Just a moment</p>'), isFalse);
    expect(
      weasylPopularHtmlUsable('<input type="password">'),
      isFalse,
    );
    expect(weasylPopularHtmlUsable('<p>empty</p>'), isFalse);
  });
}
