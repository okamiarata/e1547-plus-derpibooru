import 'dart:convert';
import 'package:e1547/app/data/link.dart' as app_link;
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// Custom Host gallery sources added manually by the user:
/// Artist Alley, FurYCH, YCH.art, Commissions.gg,
/// YCH.Commishes, Commiss.io, VGen, FurForge and FurTrack.
/// None is a preset or recommendation.
void main() {
  setUpAll(initializeTestApp);

  CustomHostSource source(CustomHostSourceId id) =>
      customHostGallerySources.firstWhere((s) => s.id == id);

  group('registry and sign-in detection', () {
    test('all nine are detected, none is a preset', () {
      expect(customHostGallerySources, hasLength(9));
      for (final CustomHostSource s in customHostGallerySources) {
        expect(customHostSignInMethod(s.host), s.signInMethod);
        expect(
          customHostSignInMethod('https://www.${s.host}/x'),
          s.signInMethod,
        );
        expect(isCustomHostOnlySource(s.baseUrl), isTrue);
        expect(
          sourcePresets.any(
            (preset) => bareCustomHostName(preset.host) == s.host,
          ),
          isFalse,
          reason: '${s.name} must stay Custom Host only',
        );
      }
      expect(
        source(CustomHostSourceId.furTrack).signInMethod,
        'Website session (optional)',
      );
      expect(source(CustomHostSourceId.furTrack).websiteSession, isTrue);
      for (final CustomHostSource s in customHostGallerySources) {
        expect(s.websiteSession, isTrue, reason: s.name);
      }
    });

    test('identity status: guest ok, named needs session', () {
      Identity identity(String host, String? username, [String? cookie]) =>
          Identity(
            id: 1,
            host: host,
            username: username,
            headers: cookie == null ? null : {'cookie': cookie},
          );
      expect(
        identityStatus(identity('https://vgen.co', null)),
        IdentityStatus.ok,
      );
      expect(
        identityStatus(identity('https://vgen.co', 'artist')),
        IdentityStatus.warning,
      );
      expect(
        identityStatus(identity('https://vgen.co', 'artist', 'session_id=abc')),
        IdentityStatus.ok,
      );
      expect(
        identityStatus(identity('https://www.furtrack.com', null)),
        IdentityStatus.ok,
      );
      expect(
        identityStatus(identity('https://www.furtrack.com', 'alice')),
        IdentityStatus.warning,
      );
    });

    test('capture readiness needs cookie plus login proof', () {
      expect(
        customHostCaptureSessionReady(
          cookies: {'theme': 'dark', '_ga': 'x'},
          pageHtml: '<a>Log out</a>',
        ),
        isFalse,
      );
      expect(
        customHostCaptureSessionReady(
          cookies: {'session_id': 'abc'},
          pageHtml: '<form><input type="password"></form>',
          pageUrl: 'https://vgen.co/login',
          expectedUsername: 'artist',
        ),
        isFalse,
      );
      expect(
        customHostCaptureSessionReady(
          cookies: {'session_id': 'abc'},
          pageHtml: '<a href="/logout">Log out</a>',
        ),
        isTrue,
      );
      expect(
        customHostCaptureSessionReady(
          cookies: {'auth_token': 'abc'},
          pageHtml: '<p>Welcome artist</p>',
          pageUrl: 'https://vgen.co/',
          expectedUsername: 'artist',
        ),
        isTrue,
      );
      expect(
        customHostCaptureSessionReady(
          cookies: {'session_id': 'abc'},
          pageHtml: 'Just a moment... Log out',
        ),
        isFalse,
      );
    });

    test('cookies only go to own host', () {
      final CustomHostSource commishes = source(
        CustomHostSourceId.ychCommishes,
      );
      expect(
        customHostCookieAllowed(
          commishes,
          Uri.parse('https://ych.commishes.com/'),
        ),
        isTrue,
      );
      expect(
        customHostCookieAllowed(
          commishes,
          Uri.parse('https://www.ych.commishes.com/'),
        ),
        isTrue,
      );
      expect(
        customHostCookieAllowed(
          commishes,
          Uri.parse('https://portfolio.commishes.com/user/x/'),
        ),
        isFalse,
      );
      expect(
        customHostCookieAllowed(
          source(CustomHostSourceId.vgen),
          Uri.parse('https://storage.vgen.co/uploads/x.webp'),
        ),
        isFalse,
      );
      // §530: the ExHentai website session rides only to
      // exhentai.org itself — never to E-Hentai or to the
      // ehgt/hath media CDNs (those get Referer + UA only).
      final CustomHostSource exhentai = source(CustomHostSourceId.exHentai);
      expect(
        customHostCookieAllowed(
          exhentai,
          Uri.parse('https://exhentai.org/g/1/0123456789/'),
        ),
        isTrue,
      );
      for (final String url in [
        'https://e-hentai.org/g/1/0123456789/',
        'https://ehgt.org/t1.jpg',
        'https://xyz.hath.network/full1.jpg',
        'https://api.e-hentai.org/api.php',
      ]) {
        expect(
          customHostCookieAllowed(exhentai, Uri.parse(url)),
          isFalse,
          reason: url,
        );
      }
    });
  });

  group('link parsing', () {
    final Map<String, String> posts = {
      'https://artistalley.org/@the-help-studio/adoptable-auction-hulken':
          'post',
      'https://furych.com/en/listings/8f3fca2d-5011-4547-929a-d8edab0d983e':
          'post',
      'https://ych.art/auction/248485': 'post',
      'https://www.commissions.gg/edeneclipsevt?detailId=0123456789abcdef01234567':
          'post',
      'https://ych.commishes.com/auction/show/5RS8E/close-view-ych/': 'post',
      'https://portfolio.commishes.com/upload/show/123/': 'post',
      'https://commiss.io/listings/Z1bZ': 'post',
      'https://vgen.co/artist/service/ych/01234567-89ab-cdef-0123-456789abcdef':
          'post',
      'https://furforge.com/listing/jay-naylor-bw-print-set-1/339/': 'post',
      'https://www.furtrack.com/p/2414373': 'post',
    };
    test('detail links parse as posts and register URL', () {
      for (final String url in posts.keys) {
        final CustomHostLink? link = parseCustomHostLink(url);
        expect(link, isNotNull, reason: url);
        expect(link!.kind, 'post', reason: url);
        expect(customHostPostUrlForId(link.postId), url);
        final app_link.Link? appLink = const app_link.CustomHostLinkParser()
            .parse(url);
        expect(appLink?.type, app_link.LinkType.post, reason: url);
        expect(appLink?.host, link.source.baseUrl, reason: url);
      }
    });

    test('profile links parse as users', () {
      final Map<String, String> users = {
        'https://artistalley.org/@the-help-studio': 'the-help-studio',
        'https://ych.art/user/zilverlight/auctions': 'zilverlight',
        'https://www.commissions.gg/edeneclipsevt': 'edeneclipsevt',
        'https://ych.commishes.com/user/some_artist/': 'some_artist',
        'https://commiss.io/za-owl': 'za-owl',
        'https://vgen.co/someartist': 'someartist',
        'https://furforge.com/store/some-shop': 'some-shop',
        'https://www.furtrack.com/user/Summer_Rine/photography': 'Summer_Rine',
        'https://furych.com/en/artists/tuan2696': 'tuan2696',
      };
      users.forEach((url, username) {
        final CustomHostLink? link = parseCustomHostLink(url);
        expect(link?.kind, 'user', reason: url);
        expect(link?.username, username, reason: url);
      });
    });

    test('FurTrack index link becomes search tags', () {
      final CustomHostLink? link = parseCustomHostLink(
        'https://www.furtrack.com/index/fox+maker:topdogstudios',
      );
      expect(link?.kind, 'search');
      expect(link?.searchTags, 'fox maker:topdogstudios');
    });
  });

  group('search plans', () {
    test('FurTrack canonical credit routes and AND', () {
      final CustomHostSource furtrack = source(CustomHostSourceId.furTrack);
      expect(
        customHostSearchPlan(furtrack, 'fox canine').url,
        'https://www.furtrack.com/index/fox+canine',
      );
      expect(
        customHostSearchPlan(
          furtrack,
          'maker:topdogstudios photographer:summer_rine '
          'character:cajun_awd event:furvine_2026-12 species:canine',
        ).url,
        'https://www.furtrack.com/index/maker:topdogstudios+'
        'photographer:summer_rine+character:cajun_awd+'
        'event:furvine_2026-12+species:canine',
      );
      expect(
        customHostSearchPlan(furtrack, 'fursuiter:cajun_awd').url,
        'https://www.furtrack.com/index/character:cajun_awd',
      );
      expect(
        customHostSearchPlan(furtrack, 'user:Summer_Rine').url,
        'https://www.furtrack.com/user/Summer_Rine/photography',
      );
      expect(
        () => customHostSearchPlan(furtrack, 'rating:e'),
        throwsA(isA<CustomHostException>()),
      );
    });

    test('artist search goes to uploads/profile route', () {
      expect(
        customHostSearchPlan(
          source(CustomHostSourceId.artistAlley),
          'user:the-help-studio',
        ).url,
        'https://artistalley.org/@the-help-studio',
      );
      expect(
        customHostSearchPlan(
          source(CustomHostSourceId.ychCommishes),
          'user:some_artist',
        ).url,
        'https://portfolio.commishes.com/user/some_artist/',
      );
      expect(
        customHostSearchPlan(
          source(CustomHostSourceId.furForge),
          'user:some-shop',
        ).url,
        'https://furforge.com/store/some-shop',
      );
      expect(
        customHostSearchPlan(
          source(CustomHostSourceId.furYch),
          'user:tuan2696',
        ).url,
        'https://furych.com/en/artists/tuan2696',
      );
      expect(
        customHostSearchPlan(source(CustomHostSourceId.ychArt), 'anime').url,
        'https://ych.art/search/anime?active_page=1&past_page=1&user_page=1',
      );
      expect(
        customHostSearchPlan(source(CustomHostSourceId.vgen), 'fox').url,
        'https://vgen.co/search?q=fox',
      );
    });

    test('Commiss.io needs user, NSFW only explicit opt-in', () {
      final CustomHostSource commiss = source(CustomHostSourceId.commissIo);
      expect(
        () => customHostSearchPlan(commiss, ''),
        throwsA(isA<CustomHostException>()),
      );
      expect(
        customHostSearchPlan(commiss, 'user:za-owl').url,
        'https://commiss.io/za-owl',
      );
      expect(
        customHostSearchPlan(commiss, 'user:za-owl').url,
        isNot(contains('view_nsfw')),
      );
      expect(
        customHostSearchPlan(commiss, 'user:za-owl rating:e').url,
        contains('view_nsfw=true'),
      );
    });

    test('FurForge adult gate only explicit opt-in', () {
      final CustomHostSource forge = source(CustomHostSourceId.furForge);
      expect(customHostSearchPlan(forge, '').url, isNot(contains('agree')));
      expect(
        customHostSearchPlan(forge, 'rating:e').url,
        contains('agree_adult=1'),
      );
    });

    test('SFW-only sources reject rating:e, favorites read-only', () {
      expect(
        () => customHostSearchPlan(
          source(CustomHostSourceId.artistAlley),
          'rating:e',
        ),
        throwsA(isA<CustomHostException>()),
      );
      expect(
        () => customHostSearchPlan(source(CustomHostSourceId.vgen), 'fav:x'),
        throwsA(isA<CustomHostException>()),
      );
    });

    test('tag chips map to artist and credit searches', () {
      expect(customHostTagSearchTag('artist', 'someone'), 'user:someone');
      expect(customHostTagSearchTag('maker', 'topdog'), 'maker:topdog');
      expect(
        customHostTagSearchTag('photographer', 'summer'),
        'photographer:summer',
      );
      expect(customHostTagSearchTag('general', 'fox'), 'fox');
      expect(uploaderSearchTag('https://vgen.co', 'someone'), 'user:someone');
      expect(
        uploaderSearchTag('https://www.furtrack.com', 'Summer_Rine'),
        'user:Summer_Rine',
      );
    });
  });

  group('HTML mapping', () {
    test('Artist Alley cards map title price artist media', () {
      final CustomHostSource alley = source(CustomHostSourceId.artistAlley);
      const String html = r'''
<html><body>
<a href="/@the-help-studio/adoptable-auction-hulken">
  <img src="https://cdn.artistalley.org/x/320w.webp"
       srcset="https://cdn.artistalley.org/x/640w.webp 640w">
  <h3>Hulken adoptable</h3><span>\$120 · 7 days</span>
</a>
</body></html>''';
      final List<Post> posts = customHostListPageFromHtml(
        alley,
        html,
        pageUrl: 'https://artistalley.org/browse/commissions',
      );
      expect(posts, hasLength(1));
      expect(posts.first.uploaderName, 'the-help-studio');
      expect(posts.first.file, contains('640w.webp'));
      expect(posts.first.description, contains('Hulken'));
      expect(posts.first.description, contains(r'$120'));
      expect(posts.first.rating, Rating.s);
      expect(isCustomHostPartialPost(posts.first), isTrue);
    });

    test('Artist Alley and Commissions.gg home routes', () {
      expect(
        customHostBrowseUrl(source(CustomHostSourceId.artistAlley)),
        'https://artistalley.org/browse?sort=newest',
      );
      expect(
        customHostBrowseUrl(source(CustomHostSourceId.commissionsGg)),
        'https://www.commissions.gg/commissions/illustrations',
      );
      expect(
        customHostSearchPlan(source(CustomHostSourceId.commissionsGg), '').url,
        'https://www.commissions.gg/commissions/illustrations'
        '?filters=eyJyYXRpbmciOlsic2Z3Iiwic3VnZ2VzdGl2ZSIsInZpb2xlbmNlIl19',
      );
      expect(
        customHostSearchPlan(
          source(CustomHostSourceId.commissionsGg),
          '',
          nsfwHidden: true,
        ).url,
        'https://www.commissions.gg/commissions/illustrations'
        '?filters=eyJyYXRpbmciOlsic2Z3Il19',
      );
    });

    test('next page only from served continuation, never page=N', () {
      final CustomHostSource alley = source(CustomHostSourceId.artistAlley);
      expect(
        customHostNextPageUrl(
          alley,
          '<html><body><a href="/browse?sort=newest&cursor=abc">'
          'Load more</a></body></html>',
          pageUrl: 'https://artistalley.org/browse?sort=newest',
        ),
        'https://artistalley.org/browse?sort=newest&cursor=abc',
      );
      expect(
        customHostNextPageUrl(
          alley,
          '<html><body>no continuation</body></html>',
          pageUrl: 'https://artistalley.org/browse?sort=newest',
        ),
        isNull,
      );
      // Artist Alley Home is browse?sort=newest; continuation
      // may arrive as a data attribute or RSC payload field.
      expect(
        customHostNextPageUrl(
          alley,
          '<html><body><button data-next-url='
          '"/browse?sort=newest&cursor=xyz">More</button></body></html>',
          pageUrl: 'https://artistalley.org/browse?sort=newest',
        ),
        'https://artistalley.org/browse?sort=newest&cursor=xyz',
      );
      expect(
        customHostNextPageUrl(
          alley,
          r'<html><body><script>self.__next_f.push([1,'
          r'"{\"nextUrl\":\"/browse?sort=newest&cursor=rsc1\"}"])'
          r'</script></body></html>',
          pageUrl: 'https://artistalley.org/browse?sort=newest',
        ),
        'https://artistalley.org/browse?sort=newest&cursor=rsc1',
      );
    });

    test('Artist Alley browse continuation and RSC page', () {
      final CustomHostSource alley = source(CustomHostSourceId.artistAlley);
      const String html =
          r'<script>self.__next_f.push([1,"{\"next\":{\"page\":2,'
          r'\"asOf\":\"2026-12-10T06:05:31.873Z\"},\"source\":'
          r'{\"from\":\"browse\",\"query\":{\"kinds\":\"$undefined\",'
          r'\"sort\":\"newest\",\"kind\":\"commission\"}}}"])</script>';
      final ArtistAlleyContinuation? continuation =
          artistAlleyContinuationFromText(html);
      expect(continuation?.page, 2);
      expect(continuation?.asOf, '2026-12-10T06:05:31.873Z');
      expect(artistAlleyBrowseBody(continuation!), [
        {
          'from': 'browse',
          'query': {'sort': 'newest', 'kind': 'commission'},
        },
        {'page': 2, 'asOf': '2026-12-10T06:05:31.873Z'},
      ]);
      const String rsc =
          '0:{"a":"\$@1"}\n'
          '1:{"items":[{"title":"Work","storeSlug":"artist",'
          '"image":{"url":"https://cdn.artistalley.org/x/640w.webp"},'
          '"categorySlugs":["commissions"],"kind":"commission",'
          '"href":"/@artist/work"}],"next":{"page":3,'
          '"asOf":"2026-12-10T06:05:31.873Z"}}';
      final result = artistAlleyPageFromRsc(
        alley,
        rsc,
        pageUrl: 'https://artistalley.org/browse?sort=newest',
        previous: continuation,
      );
      expect(result.posts, hasLength(1));
      expect(
        result.posts.single.sources.single,
        'https://artistalley.org/@artist/work',
      );
      expect(result.posts.single.uploaderName, 'artist');
      expect(result.next?.page, 3);
      expect(result.next?.source, continuation.source);
    });

    test('Commissions.gg homepage mixed list payload', () {
      final CustomHostSource gg = source(CustomHostSourceId.commissionsGg);
      final String payload = base64Encode(
        utf8.encode(
          jsonEncode({
            'status': 200,
            'data': {
              'docs': [
                {
                  'kind': 'service',
                  'item': {
                    '_id': '6a3567667406f73c0ade67523',
                    'title': 'Chibi',
                    'currency': 'USD',
                    'listingPrice': 25,
                    'suitableAudience': ['suggestive'],
                    'publicMedia': [
                      {
                        'file': 'https://bucket.commissions.gg/uploads/x.jpg',
                        'kind': 'image',
                      },
                    ],
                    'user_details': {'userName': 'artist'},
                  },
                },
              ],
              'hasNextPage': true,
              'browseSeed': 499134,
            },
          }),
        ),
      );
      final result = commissionsGgPageFromPayload(gg, payload);
      expect(result.posts, hasLength(1));
      expect(result.posts.single.uploaderName, 'artist');
      expect(
        result.posts.single.sources.single,
        'https://www.commissions.gg/artist'
        '?detailId=6a3567667406f73c0ade67523',
      );
      expect(result.posts.single.rating.name, 'q');
      expect(result.hasNextPage, isTrue);
      expect(result.browseSeed, 499134);
    });

    test('Commissions.gg AVIF-only embedded cover skipped', () {
      final CustomHostSource gg = source(CustomHostSourceId.commissionsGg);
      const String html = '''
<html><body><script type="application/json">
[{"detailId":"0123456789abcdef01234567","username":"artist",
"title":"Work","image":"https://bucket.commissions.gg/x.avif"}]
</script></body></html>''';
      expect(
        customHostListPageFromHtml(
          gg,
          html,
          pageUrl: 'https://www.commissions.gg/?tab=commission',
        ),
        isEmpty,
      );
    });

    test('Commissions.gg RSC flight listings parse', () {
      final CustomHostSource gg = source(CustomHostSourceId.commissionsGg);
      // Listings live only in __next_f flight chunks (phone
      // evidence 2026-12-09: no readable listings).
      final String flight = jsonEncode([
        '3:',
        [
          r'$',
          'div',
          null,
          {
            'children': [
              {
                'detailId': '0123456789abcdef01234567',
                'username': 'edeneclipsevt',
                'title': 'Full-Body Render',
                'image': 'https://bucket.commissions.gg/x.jpg',
                'rating': 'sfw',
              },
            ],
          },
        ],
      ]);
      final String html =
          '<html><body><script>self.__next_f.push([1,'
          '${jsonEncode(flight)}])</script></body></html>';
      final List<Post> posts = customHostListPageFromHtml(
        gg,
        html,
        pageUrl: 'https://www.commissions.gg/commissions/illustrations',
      );
      expect(posts, hasLength(1));
      expect(posts.single.uploaderName, 'edeneclipsevt');
      expect(posts.single.description, contains('Full-Body Render'));
      expect(
        posts.single.sources.single,
        contains('detailId=0123456789abcdef01234567'),
      );
    });

    test('Commissions.gg background-image cards parse', () {
      final CustomHostSource gg = source(CustomHostSourceId.commissionsGg);
      const String html =
          '<a href="/edeneclipsevt?detailId=0123456789abcdef01234567">'
          '<div style="background-image:url('
          "'https://bucket.commissions.gg/cover.jpg')\"></div>"
          '<span>Full-Body Render</span></a>';
      final List<Post> posts = customHostListPageFromHtml(
        gg,
        html,
        pageUrl: 'https://www.commissions.gg/commissions/illustrations',
      );
      expect(posts, hasLength(1));
      expect(posts.single.file, 'https://bucket.commissions.gg/cover.jpg');
    });

    test('Google round-trip lights check on blank return page', () {
      // Grey SPA after Google sign-in: no markers render,
      // but the provider round-trip + session cookie on the
      // source host is proof. Without the round-trip the
      // same blank page proves nothing (guest-safe).
      const Map<String, String> cookies = {
        '__Secure-next-auth.session-token': 'abc123',
      };
      expect(
        customHostCaptureSessionReady(
          cookies: cookies,
          pageHtml: '',
          pageUrl: 'https://www.commissions.gg/',
          host: 'https://www.commissions.gg',
          returnedFromExternalAuth: true,
        ),
        isTrue,
      );
      expect(
        customHostCaptureSessionReady(
          cookies: cookies,
          pageHtml: '',
          pageUrl: 'https://www.commissions.gg/',
          host: 'https://www.commissions.gg',
        ),
        isFalse,
      );
      expect(
        customHostCaptureSessionReady(
          cookies: cookies,
          pageHtml: '',
          pageUrl: 'https://accounts.google.com/signin',
          host: 'https://www.commissions.gg',
          returnedFromExternalAuth: true,
        ),
        isFalse,
      );
    });

    test('FurTrack detail keeps role credits selectable', () {
      final CustomHostSource furtrack = source(CustomHostSourceId.furTrack);
      const String html = '''
<html><head>
<meta property="og:title" content="Cajun awd">
<meta property="og:image" content="https://www.furtrack.com/img/1.jpg">
</head><body><main>
<p>Added by Summer_Rine</p>
<a href="/index/character:cajun_awd">cajun_awd</a>
<a href="/index/maker:topdogstudios">topdogstudios</a>
<a href="/index/photographer:summer_rine">summer_rine</a>
<a href="/index/event:furvine_2026-12">furvine</a>
<a href="/index/species:canine">canine</a>
</main></body></html>''';
      final Post? post = customHostPostFromDetailHtml(
        furtrack,
        html,
        url: 'https://www.furtrack.com/p/2414373',
      );
      expect(post, isNotNull);
      expect(post!.rating, Rating.s);
      expect(post.tags['character'], contains('cajun_awd'));
      expect(post.tags['maker'], contains('topdogstudios'));
      expect(post.tags['photographer'], contains('summer_rine'));
      expect(post.description, contains('Maker: topdogstudios'));
      expect(post.description, contains('Photographer: summer_rine'));
    });

    test('YCH.Commishes extensionless image cards parse', () {
      final CustomHostSource source = customHostGallerySourceForHost(
        'ych.commishes.com',
      )!;
      const String html =
          '<a class="auction-card" '
          'href="/auction/show/65ARR/the-crimson-veil/">'
          '<img src="https://ych.commishes.com/image/thumb/6466427/'
          '?adult=plz" class="preview">'
          '<span class="title">The Crimson Veil</span></a>';
      final List<Post> posts = customHostListPageFromHtml(
        source,
        html,
        pageUrl: 'https://ych.commishes.com/',
      );
      expect(posts, hasLength(1));
      expect(posts.single.preview, contains('/image/thumb/6466427/'));
    });

    test('YCH.Commishes explicit cards get adult thumb + explicit tag', () {
      // Signed-in list HTML may omit ?adult=plz (the browser
      // cookie unlocks it); a bare image request then gets
      // the Explicit placeholder (phone evidence 2026-12-09).
      final CustomHostSource commishes = source(
        CustomHostSourceId.ychCommishes,
      );
      const String html =
          '<a class="auction-card" '
          'href="/auction/show/65DO8/good-view-ych/">'
          '<img src="https://ych.commishes.com/image/thumb/6466428/" '
          'class="preview">'
          '<span class="title">Good View YCH</span>'
          '<span>Explicit Promoted furry</span></a>';
      final List<Post> posts = customHostListPageFromHtml(
        commishes,
        html,
        pageUrl: 'https://ych.commishes.com/category/furry',
      );
      expect(posts, hasLength(1));
      expect(posts.single.preview, contains('adult=plz'));
      expect(posts.single.file, contains('adult=plz'));
      expect(posts.single.rating, Rating.e);
      // NSFW-off local hiding keys on this tag.
      expect(posts.single.allTags, contains('explicit'));

      final Post? detail = customHostPostFromDetailHtml(
        commishes,
        '<html><head>'
        '<meta property="og:title" content="Good View YCH">'
        '<meta property="og:image" '
        'content="https://ych.commishes.com/image/6466428/">'
        '</head><body><main><p>Explicit furry</p></main>'
        '</body></html>',
        url: 'https://ych.commishes.com/auction/show/65DO8/good-view-ych/',
      );
      expect(detail, isNotNull);
      expect(detail!.file, contains('adult=plz'));
      expect(detail.allTags, contains('explicit'));
      // Detail full form is placeholder-prone: preview and
      // sample must be the proven-real thumb, never the
      // full form, or returning to the grid shows Explicit
      // on the tile (phone evidence 2026-12-10).
      expect(
        detail.preview,
        'https://ych.commishes.com/image/thumb/6466428/?adult=plz',
      );
      expect(detail.sample, detail.preview);
      expect(detail.file, 'https://ych.commishes.com/image/6466428/?adult=plz');

      // Merged onto its list card, the exact list thumb wins.
      final Post? merged = customHostPostFromDetailHtml(
        commishes,
        '<html><head>'
        '<meta property="og:title" content="Good View YCH">'
        '<meta property="og:image" '
        'content="https://portfolio.commishes.com/image/6466428/">'
        '</head><body><main><p>Explicit furry</p></main>'
        '</body></html>',
        url: 'https://ych.commishes.com/auction/show/65DO8/good-view-ych/',
        listPost: posts.single,
      );
      expect(merged, isNotNull);
      expect(merged!.preview, posts.single.preview);
      expect(merged.sample, contains('/image/thumb/6466428/'));
      // Sibling-subdomain full form also gets adult=plz.
      expect(merged.file, contains('adult=plz'));

      final page = ychCommishesCategoryFromPayload(
        commishes,
        '[{"id":6466429,"title":"A","artist":"bob",'
        '"rating":"explicit","slug":"65DO9"}]',
        pageUrl: 'https://ych.commishes.com/category/furry',
      );
      expect(page.posts.single.preview, contains('adult=plz'));
      expect(page.posts.single.allTags, contains('explicit'));

      // HAR 2026-12-10 category shape: numeric `user`,
      // handle in `userName`, numeric rating, altThumb.
      final harPage = ychCommishesCategoryFromPayload(
        commishes,
        '{"status":"ok","results":2,"payload":['
        '{"id":6471807,"url":"/auction/show/65G3V/gamer-ych/",'
        '"user":310317,"userId":310317,"userName":"Zephyyrryr",'
        '"title":"GAMER YCH","rating":1,"adult":true,'
        '"thumb":"https://ych.commishes.com/image/thumb/6471807/",'
        '"altThumb":"https://ych.commishes.com/image/thumb/6471807/?adult=plz"},'
        '{"id":6470940,"url":"/auction/show/65G3W/shock-ych/",'
        '"user":1,"userName":"bob","title":"Shock","rating":3,'
        '"adult":true,"thumb":"https://ych.commishes.com/image/thumb/6470940/"}]}',
        pageUrl: 'https://ych.commishes.com/category/furry/',
      );
      expect(harPage.posts.first.uploaderName, 'Zephyyrryr');
      expect(harPage.posts.first.tags['artist'], contains('zephyyrryr'));
      expect(harPage.posts.first.allTags, contains('questionable'));
      expect(harPage.posts.first.allTags, contains('furry'));
      expect(harPage.posts.last.allTags, contains('shock'));
      // Scroll cursor is the last payload id (limit=<id>).
      expect(harPage.lastNumericId, 6470940);

      // HAR detail JSON shape.
      final Post? detailJson = ychCommishesDetailFromPayload(
        commishes,
        '{"result":"ok","payload":{"id":6471628,"user":83470,'
        '"username":"Nasko","title":"Big YCH","subtitle":"gif",'
        '"description":"body","rating":2,"adult":true,'
        '"media":{"preview":"https://ych.commishes.com/image/resize/6471628/",'
        '"thumb":"https://ych.commishes.com/image/thumb/6471628/",'
        '"original":"https://ych.commishes.com/image/download/6471628/"}}}',
        url: 'https://ych.commishes.com/auction/show/65FUC/big-ych/',
      );
      expect(detailJson, isNotNull);
      expect(detailJson!.uploaderName, 'Nasko');
      expect(detailJson.allTags, contains('explicit'));
      expect(detailJson.preview, contains('/image/thumb/6471628/'));
      expect(detailJson.file, contains('/image/resize/6471628/'));
    });

    test('YCH.art detail without a date completes with nsfw tag', () {
      final CustomHostSource ych = source(CustomHostSourceId.ychArt);
      const String html = '''
<html><head>
<meta property="og:title" content="Bondage YCH">
<meta property="og:image" content="https://cdn.ych.art/auctions/artist/x.png">
</head><body><main>
<a href="/user/someartist">someartist</a>
<p>NSFW auction, furry</p>
</main></body></html>''';
      final Post? post = customHostPostFromDetailHtml(
        ych,
        html,
        url: 'https://ych.art/auction/123',
      );
      expect(post, isNotNull);
      // Completed detail: no infinite skeleton (2026-12-08).
      expect(isCustomHostPartialPost(post!), isFalse);
      expect(post.uploaderName, 'someartist');
      expect(post.tags['artist'], contains('someartist'));
      expect(post.allTags, contains('nsfw'));
      expect(post.description, contains('Bondage YCH'));
    });

    test('YCH.art JSON list page maps auctions', () {
      final CustomHostSource ych = source(CustomHostSourceId.ychArt);
      final List<Post> posts = ychArtListPageFromJson(
        ych,
        '{"result":"success","auctions":['
        '{"path":284213,"title":"A YCH","blurb":"anim",'
        '"username":"onnni8","rating":2,"image":"a.gif",'
        '"custom_thumbnail":0,"categories":["furry"]},'
        '{"path":284214,"title":"Safe YCH","username":"bob",'
        '"rating":1,"image":"b.png","custom_thumbnail":1,'
        '"categories":["pony"]}]}',
      );
      expect(posts, hasLength(2));
      expect(posts.first.sources.first, 'https://ych.art/auction/284213');
      expect(posts.first.uploaderName, 'onnni8');
      expect(posts.first.file, contains('cdn.ych.art/auctions/onnni8/a.gif'));
      expect(posts.first.allTags, contains('nsfw'));
      expect(posts.last.file, contains('cdn.ych.art/thumbnails/bob/b.png'));
      expect(posts.last.allTags, isNot(contains('nsfw')));
    });

    test('VGen detail completes with sensitive category tags', () {
      final CustomHostSource vgen = source(CustomHostSourceId.vgen);
      const String html = '''
<html><head>
<meta property="og:title" content="YCH slot">
<meta property="og:image" content="https://storage.vgen.co/x.webp">
</head><body><main>
<a href="/someartist">someartist</a>
<p>Sensitive Content: Sexual nudity (18+)</p>
</main></body></html>''';
      final Post? post = customHostPostFromDetailHtml(
        vgen,
        html,
        url: 'https://vgen.co/someartist/service/ych/abc',
      );
      expect(post, isNotNull);
      expect(isCustomHostPartialPost(post!), isFalse);
      expect(
        post.allTags.join(' ').toLowerCase(),
        contains('sexual_nudity_18'),
      );
    });

    test('embedded JSON detail candidate maps when link is real', () {
      final CustomHostSource vgen = source(CustomHostSourceId.vgen);
      const String html = '''
<html><head><script type="application/ld+json">
{"name":"YCH slot","url":"https://vgen.co/artist/service/ych/abc",
 "image":"https://storage.vgen.co/uploads/ych.webp",
 "author":{"name":"artist"},"offers":{"price":"50","priceCurrency":"USD"}}
</script></head><body></body></html>''';
      final List<Post> posts = customHostListPageFromHtml(
        vgen,
        html,
        pageUrl: 'https://vgen.co/artist',
      );
      expect(posts, hasLength(1));
      expect(posts.first.uploaderName, 'artist');
      expect(posts.first.file, contains('storage.vgen.co'));
    });

    test('profile HTML builds user, missing profile is null', () {
      final CustomHostSource commiss = source(CustomHostSourceId.commissIo);
      final User? user = customHostUserFromProfileHtml(
        commiss,
        '<html><head><meta property="og:image" '
        'content="https://images.commiss.io/avatar.png">'
        '<meta name="description" content="Artist bio"></head></html>',
        username: 'za-owl',
        url: 'https://commiss.io/za-owl',
        postCount: 3,
      );
      expect(user?.name, 'za-owl');
      expect(user?.avatarUrl, contains('avatar.png'));
      expect(
        customHostUserFromProfileHtml(
          commiss,
          '<html><body>Profile not found</body></html>',
          username: 'nope',
          url: 'https://commiss.io/nope',
        ),
        isNull,
      );
    });
  });

  group('studio links', () {
    test('published URL parse/manual round trip', () {
      const String url = 'https://www.furtrack.com/p/2414373';
      final parsed = parsePublishedPostUrl(url);
      expect(parsed?.host, 'furtrack.com');
      expect(parsed?.url, url);
      expect(
        manualPublishedUrl(
          host: 'https://www.furtrack.com',
          postId: parsed!.postId!,
        ),
        url,
      );
    });
  });
}
