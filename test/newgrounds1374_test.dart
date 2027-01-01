import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1374 (Okami 2027-01-01 10:49 CST, Android build
/// §1344–§1351): media 200 ok, vote 5 ok, fave
/// no-form, availability RSS 404 on a healthy host.
void main() {
  const String pageUrl = 'https://www.newgrounds.com/art/view/a/work';

  test('§1374 escaped route + users route first still found', () {
    final String html =
        '<html><head><meta name="csrf-token" content="tok"></head><body>'
        '<button class="fave-btn" data-url="/favorites/users/42/follow">'
        'Follow</button>'
        r'<script>var fave = "\/favorites\/art\/1374\/favorite";</script>'
        '</body></html>';
    final NewgroundsFavoriteForm? form = newgroundsFavoriteFormFromPageHtml(
      html,
      pageUrl: pageUrl,
    );
    expect(
      form?.action,
      'https://www.newgrounds.com/favorites/art/1374/favorite',
    );
    expect(form?.alreadyFavorited, isFalse);
    expect(newgroundsFavoriteDiagnostics(html), contains('routes=1'));
  });

  test('§1374 fave button data attrs name kind/id', () {
    const String html =
        '<meta name="csrf-token" content="tok">'
        '<button class="fave-btn active" data-fave-type="art" '
        'data-fave-id="1374">Favorite</button>';
    final NewgroundsFavoriteForm? form = newgroundsFavoriteFormFromPageHtml(
      html,
      pageUrl: pageUrl,
    );
    expect(
      form?.action,
      'https://www.newgrounds.com/favorites/art/1374/favorite',
    );
    expect(form?.alreadyFavorited, isTrue);
    expect(form?.method, 'DELETE');
  });

  test('§1374 several unshaped routes = no form, never guessed', () {
    const String html =
        '<script>var a="/favorites/art/111/favorite";'
        'var b="/favorites/art/222/favorite";</script>';
    expect(newgroundsFavoriteFormFromPageHtml(html, pageUrl: pageUrl), isNull);
    expect(newgroundsFavoriteDiagnostics(html), contains('routes=2'));
  });

  test('§1374 availability no longer probes retired RSS', () {
    final String account = File(
      'lib/account/data/client.dart',
    ).readAsStringSync();
    expect(account, isNot(contains("'/feeds/latestsubmissions.rss'")));
    expect(account, contains('§1374'));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains("'diag': faveDiag"));
  });
}
