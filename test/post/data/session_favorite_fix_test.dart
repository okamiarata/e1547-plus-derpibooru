import 'dart:convert';

import 'package:e1547/account/account.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/fanfic.dart';
import 'package:flutter_test/flutter_test.dart';

/// FurTrack session proof, SoFurry turbo-stream detail/fanfic
/// and Tailspace detail/favorite-form fixes (phone evidence
/// 2026-12-09). Live sites remain phone proof.
void main() {
  group('FurTrack/Custom Host session proof', () {
    const String token = 'abcdefghijklmnopqrstuvwxyz0123456789ABCD';

    test('web storage token lights proof off the login page', () {
      expect(
        customHostCaptureSessionReady(
          cookies: const {},
          pageHtml: 'Home Upload',
          pageUrl: 'https://www.furtrack.com/',
          webStorage: const {'authToken': token},
          host: 'www.furtrack.com',
        ),
        isTrue,
      );
    });

    test('guest home without credential does not light', () {
      expect(
        customHostCaptureSessionReady(
          cookies: const {'theme': 'dark'},
          pageHtml: 'Home Log In Sign Up',
          pageUrl: 'https://www.furtrack.com/',
          host: 'www.furtrack.com',
        ),
        isFalse,
      );
    });

    test('expired and guest JWTs do not light', () {
      String jwt(Map<String, Object?> payload) {
        String part(Object? v) =>
            base64Url.encode(utf8.encode(jsonEncode(v))).replaceAll('=', '');
        return '${part({'alg': 'none'})}.${part(payload)}.signaturepart';
      }

      final int past = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 3600;
      expect(
        customHostCaptureSessionReady(
          cookies: const {},
          pageHtml: 'Home',
          pageUrl: 'https://www.furtrack.com/',
          webStorage: {
            'authToken': jwt({'exp': past}),
          },
          host: 'www.furtrack.com',
        ),
        isFalse,
      );
      expect(
        customHostCaptureSessionReady(
          cookies: const {},
          pageHtml: 'Home',
          pageUrl: 'https://www.furtrack.com/',
          webStorage: {
            'authToken': jwt({'role': 'guest', 'exp': past + 7200}),
          },
          host: 'www.furtrack.com',
        ),
        isFalse,
      );
    });

    test('nested user JSON token lights; profile alone does not', () {
      expect(
        customHostCaptureSessionReady(
          cookies: const {},
          pageHtml: 'Home',
          pageUrl: 'https://www.furtrack.com/',
          webStorage: {
            'user': jsonEncode({'name': 'okamiarata', 'token': token}),
          },
          host: 'www.furtrack.com',
        ),
        isTrue,
      );
      expect(
        customHostCaptureSessionReady(
          cookies: const {},
          pageHtml: 'Home',
          pageUrl: 'https://www.furtrack.com/',
          webStorage: {
            'user': jsonEncode({'name': 'okamiarata'}),
          },
          host: 'www.furtrack.com',
        ),
        isFalse,
      );
    });

    test('stored token counts as session; capture harvests apex+www', () {
      final String? encoded = encodeCustomHostWebStorageSession(const {
        'authToken': token,
      });
      expect(encoded, isNotNull);
      expect(
        hasCustomHostSession({customHostWebStorageSessionHeader: encoded!}),
        isTrue,
      );
      expect(captureUrlsForHost('www.furtrack.com'), [
        'https://furtrack.com',
        'https://www.furtrack.com',
      ]);
      expect(captureUrlsForHost('furtrack.com'), [
        'https://www.furtrack.com',
        'https://furtrack.com',
      ]);
    });
  });

  group('web session favorite forms', () {
    const String html = '''
<html><body>
<form method="post" action="/artist/NorthernLyn/post/4918/like">
<input type="hidden" name="_token" value="csrf-value">
<button type="submit">Like</button></form>
<form method="post" action="/api/like"><button>Like</button></form>
<form method="post" action="https://evil.example/like">
<button>Like</button></form>
</body></html>''';

    test('only same-site non-api forms are discovered', () {
      final List<WebSessionForm> forms = webSessionForms(
        html,
        baseUrl: 'https://tailspace.com/artist/NorthernLyn/post/4918',
        keywords: const ['like', 'favorite', 'save', 'bookmark'],
      );
      expect(forms, hasLength(1));
      expect(forms.single.fields['_token'], 'csrf-value');
      expect(pickWebSessionToggleForm(forms, want: true), isNotNull);
    });

    test('icon-only Remix form found via intent value/aria', () {
      final List<WebSessionForm> forms = webSessionForms(
        '<form method="post" action="/s/abc123">'
        '<button type="submit" name="intent" value="like" '
        'aria-label="Like"></button></form>',
        baseUrl: 'https://sofurry.com/s/abc123',
        keywords: const ['like', 'favorite'],
      );
      expect(forms, hasLength(1));
      expect(forms.single.fields['intent'], 'like');
      expect(pickWebSessionToggleForm(forms, want: true), isNotNull);
    });

    test('standalone toggle link found, profile link ignored', () {
      final List<WebSessionForm> forms = webSessionForms(
        '<a href="/s/abc/like" aria-label="Like">♥</a>'
        '<a href="/u/liker">liker</a>',
        baseUrl: 'https://sofurry.com/s/abc',
        keywords: const ['like'],
      );
      expect(forms, hasLength(1));
      expect(forms.single.url, 'https://sofurry.com/s/abc/like');
    });

    test('icon-only heart form found via class/testid/svg title', () {
      final List<WebSessionForm> forms = webSessionForms(
        '<form method="post" action="/s/nrXVYwje">'
        '<button type="submit" class="like-button" '
        'data-testid="submission-like">'
        '<svg><title>Like</title><path d="M0 0"/></svg>2'
        '</button></form>',
        baseUrl: 'https://sofurry.com/s/nrXVYwje',
        keywords: const ['like', 'favorite'],
        allowApiForms: true,
      );
      expect(forms, hasLength(1));
      expect(pickWebSessionToggleForm(forms, want: true), isNotNull);
    });

    test('control outside form associated by form id is included', () {
      final List<WebSessionForm> forms = webSessionForms(
        '<form id="like-form" method="post" action="/s/abc"></form>'
        '<button form="like-form" name="intent" value="like">'
        '♥</button>',
        baseUrl: 'https://sofurry.com/s/abc',
        keywords: const ['like'],
        allowApiForms: true,
      );
      expect(forms, hasLength(1));
      expect(forms.single.fields['intent'], 'like');
    });

    test('diagnostic counts JS button and login page, no values', () {
      final String diag = webSessionFavoriteDiagnostic(
        '<form method="get" action="/search"></form>'
        '<button aria-label="Like">♥</button>'
        '<input type="password" value="secret-value">',
        keywords: const ['like'],
      );
      expect(diag, contains('1 form(s) served (0 POST)'));
      expect(diag, contains('1 like-looking button(s) outside any form'));
      expect(diag, contains('password field'));
      expect(diag, isNot(contains('secret-value')));
    });

    test('Tailspace data-action toggle served, /api/ excluded', () {
      final List<WebSessionForm> forms = webSessionForms(
        '<button data-action="/artist/JedaySkayVoker/post/4917/like" '
        'aria-label="Like">♥</button>'
        '<button data-action="/api/posts/4917/like" '
        'aria-label="Like">♥</button>'
        '<form method="post" data-url="/artist/JedaySkayVoker/post/4917/favorite">'
        '<button aria-label="Favorite">♥</button></form>',
        baseUrl: 'https://tailspace.com/artist/JedaySkayVoker/post/4917',
        keywords: const ['like', 'favorite'],
      );
      expect(forms, hasLength(2));
      expect(forms.every((f) => !f.url.contains('/api/')), isTrue);
      expect(pickWebSessionToggleForm(forms, want: true), isNotNull);
    });

    test('diagnostic counts heart JS button and /api/ refs only', () {
      final String diag = webSessionFavoriteDiagnostic(
        '<button><svg class="lucide lucide-heart"></svg>0</button>'
        '<script>fetch("/api/posts/4917/like")</script>',
        keywords: const ['like'],
      );
      expect(diag, contains('1 heart-icon button(s) outside any form'));
      expect(diag, contains('1 /api/ like reference(s)'));
      expect(diag, isNot(contains('4917')));
    });

    test('remove wording is picked for unlike', () {
      final List<WebSessionForm> forms = webSessionForms(
        '<form method="post" action="/s/abc">'
        '<input type="hidden" name="intent" value="unlike">'
        '<button>Unlike</button></form>',
        baseUrl: 'https://sofurry.com/s/abc',
        keywords: const ['like'],
      );
      expect(
        pickWebSessionToggleForm(forms, want: false)?.fields['intent'],
        'unlike',
      );
    });
  });

  test('SoFurry like toggle url, csrf and result parse', () {
    expect(
      soFurryLikeUrl('nAMOVAVn'),
      'https://sofurry.com/api/submission-like/nAMOVAVn',
    );
    expect(
      soFurryCsrfToken('<meta name="csrf-token" content="tok123">'),
      'tok123',
    );
    expect(soFurryCsrfToken('<html></html>'), isNull);
    expect(soFurryLikeResult({'liked': true, 'likes': 91}), (
      liked: true,
      likes: 91,
    ));
    expect(soFurryLikeResult({'likes': 91}), isNull);
  });

  group('SoFurry turbo-stream detail', () {
    // Slot table: objects are {"_<key slot>": <value slot>}.
    String turbo() {
      final List<Object?> table = [
        {'_1': 2}, // 0 root
        r'routes/submission.$id', // 1
        {'_3': 4}, // 2
        'data', // 3
        {'_5': 6}, // 4
        'submission', // 5
        {
          '_7': 8,
          '_9': 10,
          '_11': 12,
          '_13': 14,
          '_15': 16,
          '_17': 18,
          '_19': 20,
          '_21': 22,
          '_23': 24,
          '_25': 26,
        }, // 6 submission
        'id', // 7
        'nGE7by2e', // 8
        'title', // 9
        'A work', // 10
        'rating', // 11
        20, // 12
        'publishedAt', // 13
        ['D', '2026-12-01T10:00:00.000Z'], // 14
        'author', // 15
        {'_27': 28, '_29': 30, '_31': 32}, // 16
        'content', // 17
        [33], // 18
        'tags', // 19
        [34], // 20
        'likes', // 21
        7, // 22
        'views', // 23
        123, // 24
        'comments', // 25
        2, // 26
        'handle', // 27
        'someartist', // 28
        'username', // 29
        'Some Artist', // 30
        'avatarUrl', // 31
        'https://sofurry.com/avatar.png', // 32
        {'_35': 36, '_37': 38}, // 33 content file
        'twilight', // 34
        'displayUrl', // 35
        'https://sofurry.com/file.png', // 36
        'meta', // 37
        {'_39': 40, '_41': 42}, // 38
        'width', // 39
        1600, // 40
        'height', // 41
        1200, // 42
      ];
      return '${jsonEncode(table)}\n{"extra":true}';
    }

    test('detail enriches artist/date/dims/stats/tags/avatar', () {
      final List<Post> posts = soFurryPostsFromDetail(
        turbo(),
        submissionId: 'nGE7by2e',
      );
      final Post post = posts.first;
      expect(post.uploaderName, 'someartist');
      expect(post.createdAt.year, 2026);
      expect(post.width, 1600);
      expect(post.height, 1200);
      expect(post.favCount, 7);
      expect(post.score, 123);
      expect(post.commentCount, 2);
      expect(post.tags['general'], contains('twilight'));
      expect(post.tags['artist'], ['someartist']);
      expect(post.sources, contains(soFurryUserUrl('someartist')));
      expect(soFurryAvatarForHandle('someartist'), contains('avatar.png'));
    });

    test('list HTML never parses author as the', () {
      final parsed = soFurryListPageFromHtml(
        '<html><body><a href="/s/abc123">'
        '<img src="https://sofurry.com/t.png" alt="Into the Field">'
        '</a><p>Into the Field by the river Adult</p></body></html>',
      );
      for (final Post post in parsed.posts) {
        expect(post.uploaderName?.toLowerCase(), isNot('the'));
      }
    });

    test('fanfic author rejects stopword and keeps handle', () {
      final FanficStory story = soFurryFanficFromSubmission({
        'title': 'Twilight tale',
        'rating': 20,
        'author': {'handle': 'realhandle', 'username': 'the'},
        'content': [
          {'extension': 'txt', 'text': 'Chapter text here.'},
        ],
      }, submissionId: 'abc123');
      expect(story.author, 'realhandle');
      expect(story.rating, 'Adult');
      expect(story.chapters.first.blocks, isNotEmpty);
    });
  });

  group('SoFurry user URL + liked state', () {
    test('/users/<handle> canonicalizes to /u/<handle>', () {
      final SoFurryLink? link = parseSoFurryLink(
        'https://sofurry.com/users/graedius',
      );
      expect(link?.kind, 'user');
      expect(link?.url, 'https://sofurry.com/u/graedius');
      expect(soFurryUserUrl('graedius'), 'https://sofurry.com/u/graedius');
    });

    test('liked state read from detail payload', () {
      expect(
        soFurryLikedState({
          'submission': {'id': 'abc', 'liked': true},
        }, submissionId: 'abc'),
        isTrue,
      );
      expect(
        soFurryLikedState({
          'submission': {'id': 'abc', 'title': 'x'},
        }, submissionId: 'abc'),
        isNull,
      );
    });
  });

  group('Tailspace detail', () {
    test('post detail parses date/dims/stats/avatar/description', () {
      final Post post = tailspacePostDetailFromHtml(
        '''
<html><head>
<meta property="og:title" content="Self art | Tailspace">
<script type="application/ld+json">
{"@type":"CreativeWork","name":"Self art",
"description":"Some self indulgent art",
"datePublished":"2026-11-20T12:00:00Z","keywords":"wolf, solo",
"interactionStatistic":[
 {"interactionType":"https://schema.org/LikeAction",
  "userInteractionCount":9},
 {"interactionType":"https://schema.org/CommentAction",
  "userInteractionCount":3}]}
</script></head><body>
<img src="https://pics.tailspace.com/profile-photos/nl.jpg">
<img src="https://pics.tailspace.com/post-media/4918.jpg"
 width="1080" height="1350">
<p>Rating: Explicit 42 views</p>
</body></html>''',
        artist: 'NorthernLyn',
        postId: 4918,
      );
      expect(post.uploaderName, 'NorthernLyn');
      expect(post.createdAt.year, 2026);
      expect(post.width, 1080);
      expect(post.height, 1350);
      expect(post.favCount, 9);
      expect(post.commentCount, 3);
      expect(post.score, 42);
      expect(post.description, contains('Some self indulgent art'));
      expect(
        tailspaceAvatarForArtist('NorthernLyn'),
        contains('profile-photos'),
      );
    });
  });

  group('F-List proof and cookie header', () {
    test('logged-in home lights, guest does not', () {
      expect(
        customHostCaptureSessionReady(
          cookies: const {'whatever': 'x'},
          pageHtml: 'Account Bookmarks Tracked Threads Enter the Chat',
          pageUrl: 'https://www.f-list.net/',
          host: 'www.f-list.net',
        ),
        isTrue,
      );
      expect(
        customHostCaptureSessionReady(
          cookies: const {'whatever': 'x'},
          pageHtml: 'Log in type="password"',
          pageUrl: 'https://www.f-list.net/login',
          host: 'www.f-list.net',
        ),
        isFalse,
      );
    });
    test('cookie header any case', () {
      expect(customHostCookieHeader(const {'cookie': 'a=1'}), 'a=1');
      expect(customHostCookieHeader(const {'Cookie': 'a=1'}), 'a=1');
    });
  });
}
