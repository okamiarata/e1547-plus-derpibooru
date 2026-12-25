import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1001 initial-data listing cards guest', () {
    final posts = parseComixList('''
<script id="initial-data" type="application/json">
{"queries":[{"state":{"data":{"items":[
 {"hid":"abc12","slug":"solo-leveling","title":"Solo Leveling",
  "content_rating":"safe","poster":{"medium":"https://cdn.example.test/covers/solo"}},
 {"hid":"zz999","slug":"other","title":"Other","poster":"/covers/other"}
]}}}]}
</script>''');
    expect(posts, hasLength(2));
    expect(posts.first.description, contains('Solo Leveling'));
    expect(posts.first.rating, Rating.s);
  });

  test('§1001 dom cards absolute href extensionless cover', () {
    final posts = parseComixDomCards([
      {
        'href': 'https://comix.ws/title/abc12-solo-leveling',
        'cover': 'https://cdn.example.test/covers/solo',
        'title': 'Solo Leveling',
      },
    ]);
    expect(posts, hasLength(1));
  });

  test('§1001 hidden script accepts absolute anchors', () {
    final script = comixDomCardsScript();
    expect(script, contains('a.href'));
    expect(script, isNot(contains(r'/^\/title\/')));
    expect(script, contains('data-src'));
  });
}
