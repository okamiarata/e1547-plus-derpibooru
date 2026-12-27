import 'package:e1547/post/data/hentaidb.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1091 solved streaming home without h1 is not a wall', () {
    const String home = '''
<html><head><title>HentaiDB</title>
<script src="/cdn-cgi/challenge-platform/scripts/jsd/main.js"></script>
</head><body><div class="cf-challenge"></div>
<a href="/s/abc">Serie</a><a href="/watch/1">Ep</a>
<a href="/3d/xyz">3D</a><a href="/r34/q">R34</a>
</body></html>''';
    expect(hentaiDbLooksLikeWall(home), isFalse);
    expect(
      hentaiDbLooksLikeWall(
        '<html><head><title>Just a moment...</title></head>'
        '<body><div class="cf-challenge"></div></body></html>',
      ),
      isTrue,
    );
  });
}
