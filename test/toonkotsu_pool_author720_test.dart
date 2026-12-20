import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§720 ToonKotsu pool, autor y tag (Okami 2026-12-19)', () {
    // HAR toonkotsu-open-manga shape, trimmed.
    const String mangaPage =
        '77:["\$","\$Ld7",null,{"mangaId":"wwzq61b2n",'
        '"chapters":{"heads":["wwzq61b2n~x~y7advbnszeyy~",'
        '"wwzq61b2n~x~nr3ob7xbkohq~"],'
        '"names":["Kodansha Comics (Official)","No group"],'
        '"dates":["date"],"fill":[["volume",null]],'
        '"chapters":[{"id":"0|ch0001","number":"1",'
        '"title":"DREAM","pages":75,"groups":[0]},'
        '{"id":"1|ch0001","number":"1","pages":75,'
        '"groups":[1],"alt":true},'
        '{"id":"0|ch0002","number":"2","title":"MOVING IN",'
        '"pages":73,"groups":[0]}]}}]';

    test('pool chapters come from the manga page RSC', () {
      final List<Map<String, dynamic>> rows = toonkotsuRscChapterRows(
        mangaPage,
      );
      expect(rows, hasLength(3));
      expect(rows.first['id'], 'wwzq61b2n~x~y7advbnszeyy~ch0001');
      expect(rows.first['group'], 'Kodansha Comics (Official)');
      expect(rows.first['pages'], 75);
      final Post manga = toonkotsuPostFromSeries({
        'code': 'wwzq61b2n',
        'title': 'Blue Lock',
        'authors': ['Muneyuki Kaneshiro'],
      })!;
      final List<Post> chapters = toonkotsuChapterPosts(
        rows,
        manga: manga,
        code: 'wwzq61b2n',
      );
      // One entry per chapter number, first upload wins.
      expect(chapters, hasLength(2));
      expect(chapters.first.relationships.children, hasLength(74));
      expect(chapters.first.pools!.first, isNot(chapters.last.pools!.first));
    });

    test('reader page images are the site img route', () {
      expect(
        toonkotsuPageImageUrl('wwzq61b2n~x~y7advbnszeyy~ch0001', 1),
        'https://img.toonkotsu.com/api/page/'
        'wwzq61b2n~x~y7advbnszeyy~ch0001/data/0',
      );
      expect(
        toonkotsuPageImageUrl('wwzq61b2n~x~y7advbnszeyy~ch0001', 75),
        endsWith('/data/74'),
      );
    });

    test('author slug is surname-first (itagaki-paru)', () {
      expect(toonkotsuAuthorSlugs('Paru Itagaki'), [
        'itagaki-paru',
        'paru-itagaki',
      ]);
      expect(toonkotsuAuthorSlugs('Itagaki Paru').first, 'paru-itagaki');
      expect(toonkotsuAuthorSlugs('Itagaki Paru'), contains('itagaki-paru'));
    });

    test('author match ignores name order', () {
      expect(toonkotsuAuthorMatches('Itagaki Paru', 'Paru Itagaki'), isTrue);
      expect(toonkotsuAuthorMatches('Paru Itagaki', 'Paru Itagaki'), isTrue);
      expect(toonkotsuAuthorMatches('Itagaki Paru', 'Someone Else'), isFalse);
    });

    test('tag slug for /tag/animals', () {
      expect(toonkotsuTagSlug('Animals'), 'animals');
      expect(toonkotsuTagSlug('School Life'), 'school-life');
      final ToonkotsuQuery query = toonkotsuParseQuery('tag:Animals');
      expect(query.tagNames, ['Animals']);
      expect(toonkotsuParseQuery('content:Gore').tagNames, ['Gore']);
      expect(toonkotsuParseQuery('category:Animals').tagNames, ['Animals']);
    });
  });
}
