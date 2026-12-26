import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1035 TMOHentai categories', () {
    test('tags index pills list, prohibited never', () {
      const String html = '''
<a class="tags-hub-pill" href="https://tmohentai.app/tag/milf"
  data-tag-name="milf">Milf <b>2,980</b></a>
<a class="tags-hub-pill" href="https://tmohentai.app/tag/yuri"
  data-tag-name="yuri">Yuri <b>900</b></a>
<a class="tags-hub-pill" href="https://tmohentai.app/tag/shota"
  data-tag-name="shota">Shota <b>500</b></a>
<a class="tags-hub-pill" href="https://tmohentai.app/tag/loli"
  data-tag-name="loli">Loli <b>400</b></a>
<a class="tags-hub-pill" href="https://tmohentai.app/tag/lolicon"
  data-tag-name="lolicon">Lolicon <b>300</b></a>
<a class="tags-hub-pill" href="https://tmohentai.app/tag/shotacon"
  data-tag-name="shotacon">Shotacon <b>200</b></a>
<a href="https://tmohentai.app/library/doujinshi/1/obra">Obra</a>
''';
      final List<TmoHentaiCategory> categories = parseTmoHentaiTagCategories(
        html,
      );
      expect(categories.map((c) => c.query), ['tag:milf', 'tag:yuri']);
      expect(categories.first.name, 'Milf');
      expect(categories.every((c) => c.group == 'Tags'), isTrue);
    });

    test('category queries open live routes', () {
      expect(tmoHentaiListUrl('tag:milf', 1), 'https://tmohentai.app/tag/milf');
      expect(
        tmoHentaiListUrl('type:doujinshi', 1),
        'https://tmohentai.app/biblioteca?type=doujinshi',
      );
      expect(tmoHentaiQueryProhibited('tag:shota'), isTrue);
      expect(tmoHentaiQueryProhibited('tag:loli'), isTrue);
      expect(tmoHentaiTypeCategories.map((c) => c.group).toSet(), {'Types'});
    });

    test('hentai/otros works paint and page wired', () {
      const String html = '''
<a href="/library/hentai/23956/obra-h">
  <img src="https://x.test/h.jpg" alt="Obra H"></a>
<a href="/library/otros/23970/obra-o">
  <img src="https://x.test/o.jpg" alt="Obra O"></a>
''';
      expect(parseTmoHentaiList(html), hasLength(2));
      final String page = File(
        'lib/pool/widget/manga_categories.dart',
      ).readAsStringSync();
      expect(page, contains('isTmoHentaiHost'));
      expect(page, contains("const ['Types', 'Tags']"));
      expect(page, contains('tmoHentaiCategoryList'));
    });
  });
}
