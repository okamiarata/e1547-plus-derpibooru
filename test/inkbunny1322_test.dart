import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1322 enmienda (Okami 2026-12-31 18:52 CST, PC build
/// §1310–§1321): «perdona, no era itaku, era inkbunny» —
/// Home y Hot iguales en vez de newest/trending. Hot
/// sends `order:rank`; the parser only knew score/favs
/// and fell back to create_datetime, repeating Home.
void main() {
  test('home newest, hot trending, distinct orderings', () {
    expect(inkbunnySearchQuery('').orderBy, 'create_datetime');
    expect(inkbunnySearchQuery('order:rank').orderBy, 'favs');
    expect(inkbunnySearchQuery('order:hot').orderBy, 'favs');
    expect(inkbunnySearchQuery('order:trending').orderBy, 'favs');
    expect(inkbunnySearchQuery('order:score').orderBy, 'favs');
    expect(
      inkbunnySearchQuery('order:rank').orderBy,
      isNot(inkbunnySearchQuery('').orderBy),
    );
  });
}
