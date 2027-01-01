import 'dart:io';

import 'package:e1547/post/data/hentaidb.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1240 categories are the site ?tag=/?parody= chips', () {
    final categories = parseHentaiDbCategories('''
<a class="chip" href="/comics?tag=Full%20Color">Full Color</a>
<a class="chip" href="/comics?tag=Furry">Furry</a>
<a class="chip" href="/comics?tag=Furry">Furry again</a>
<a class="chip" href="/comics?parody=Original">Original</a>
<a href="/comics/aaa">a book, not a category</a>
<a href="https://example.com/comics?tag=Furry">off-host</a>
''');
    expect(categories.map((c) => c.query), [
      'parody:original',
      'tag:full_color',
      'tag:furry',
    ]);
    expect(categories.first.group, 'Parodies');
    expect(categories.last.group, 'Tags');
    expect(categories.last.name, 'Furry');
  });

  test('§1240 prohibited category names are never listed', () {
    final categories = parseHentaiDbCategories('''
<a href="/comics?tag=Loli">Loli</a>
<a href="/comics?tag=Shota">Shota</a>
<a href="/comics?tag=Furry">Furry</a>
''');
    expect(categories.map((c) => c.name), ['Furry']);
  });

  test('§1240 page wires HentaiDB groups and gate', () {
    final String page = File(
      'lib/pool/widget/manga_categories.dart',
    ).readAsStringSync();
    expect(page, contains('hentaiDbCategoryList'));
    // §1343: Sections (Comics/R34) joined the groups.
    expect(page, contains("const ['Sections', 'Tags', 'Parodies']"));
    expect(page, contains('!hentaiDb'));
  });
}
