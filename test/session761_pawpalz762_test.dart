import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §761: saved website session = Signed in in list,
/// Edit and flow for every website-session sister,
/// whatever its real cookie name. §762: PawPalz feed
/// cards parse from the signed-in page.
void main() {
  Identity id(String host, Map<String, String>? headers) =>
      Identity(id: 1, host: host, username: 'okamiarata', headers: headers);

  test('§761 odd cookie names still count as saved session', () {
    for (final String host in [
      'https://www.newgrounds.com',
      'https://picarto.tv',
      'https://mangadex.org',
      'https://www.pawpalz.us',
      'https://hanime.tv',
      'https://sheezy.art',
      'https://www.tumblr.com',
    ]) {
      final Identity identity = id(host, {
        'Cookie': 'ng_thing=abc123; consent=yes; _ga=GA1',
      });
      expect(hasCustomHostSession(identity.headers), isTrue, reason: host);
      expect(identityStatus(identity), IdentityStatus.ok, reason: host);
      expect(
        identitySessionIssue(identity),
        IdentitySessionIssue.none,
        reason: host,
      );
    }
  });

  test('§761 pawpalz saved session without username is Signed in', () {
    final Identity identity = Identity(
      id: 2,
      host: 'https://www.pawpalz.us',
      username: null,
      headers: {customHostWebStorageSessionHeader: '{"pp_state":"x"}'},
    );
    expect(hasCustomHostSession(identity.headers), isTrue);
    expect(identityStatus(identity), IdentityStatus.ok);
    expect(identitySessionIssue(identity), IdentitySessionIssue.none);
    final Identity guest = Identity(
      id: 3,
      host: 'https://www.pawpalz.us',
      username: null,
      headers: null,
    );
    expect(identitySessionIssue(guest), IdentitySessionIssue.missing);
  });

  test('§761 transport-only cookies are not a session', () {
    final Identity identity = id('https://www.newgrounds.com', {
      'Cookie': 'consent=yes; _ga=GA1; cf_clearance=x; locale=es',
    });
    expect(hasCustomHostSession(identity.headers), isFalse);
    expect(identityStatus(identity), IdentityStatus.warning);
    expect(identitySessionActionLabel(identity), 'Sign in');
  });

  test('§762 pawpalz feed cards parse, nav/avatar skipped', () {
    const String html = '''
      <a href="/notifications"><img src="/img/bell.png"></a>
      <a href="/post/123"><img src="https://cdn.pawpalz.us/media/wolf.jpg" alt="Wolf art"></a>
      <a href="/user/someone"><img src="/avatars/someone.png"></a>
      <a href="https://www.pawpalz.us/post/124"><img src="/media/fox.png"></a>
    ''';
    final List<Post> posts = pawpalzPostsFromHtml(html);
    expect(posts.length, 2);
    expect(posts.first.sources.single, 'https://www.pawpalz.us/post/123');
    expect(posts.first.preview, contains('wolf.jpg'));
    expect(posts.first.rating, Rating.e);
  });

  test('§763 tumblr dashboard cards, not own blog', () {
    const String html =
        '<a href="https://someblog.tumblr.com/post/123/x">'
        '<img src="https://64.media.tumblr.com/abc/s540x810/wolf.jpg"></a>'
        '<img src="https://64.media.tumblr.com/avatar.png">';
    final List<Post> posts = tumblrPostsFromDashboardHtml(html);
    expect(posts.length, 1);
    expect(posts.single.uploaderName, 'someblog');
    expect(posts.single.sources.single, contains('/post/123'));
    // §761 label: saved Tumblr session is Signed in.
    final Identity identity = id('https://www.tumblr.com', {
      'Cookie': 'sid=abc; consent=yes',
    });
    expect(identityStatus(identity), IdentityStatus.ok);
    expect(identitySessionIssue(identity), IdentitySessionIssue.none);
  });

  test('§762 pawpalz JS shell fallback reads escaped images', () {
    const String html =
        r'{"img":"https:\/\/cdn.pawpalz.us\/media\/a.jpg","logo":"https://www.pawpalz.us/logo.png"}';
    final List<Post> posts = pawpalzPostsFromHtml(html);
    expect(posts.length, 1);
    expect(posts.single.preview, contains('a.jpg'));
  });
}
