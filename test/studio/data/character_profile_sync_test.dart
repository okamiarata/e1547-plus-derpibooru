import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// A profile page in the shape f-list.net actually serves (live
/// structure verified 2026-12-03 with curl): the sidebar statbox
/// with `<span class="taglabel">Gender</span>: Male`, the Info
/// tab with `<span class="taglabel">Gender:</span> Male`, the
/// description in `#tabs-1 .FormattedBlock` with `<br />`
/// separators and HTML entities, and the 100×100 avatar.
const String _fListProfileHtml = '''
<html><head><title>F-list - Taiji</title></head><body>
<div class="statbox">
<span class="taglabel">Age</span>: 24<br/>
<span class="taglabel">Gender</span>: Male<br/>
<span class="taglabel">Orientation</span>: Pansexual<br/>
<span class="taglabel">Species</span>: Kangaroo<br/>
</div>
<div id="tabs-1" class="StyledForm">
<div class='FormattedBlock' style='word-wrap:break-word;'>Hello there. My name is Taiji Zenfold.<br /> <br />I come from a small tribe &amp; I&#039;m a kangaroo.</div>
</div>
<div id="tabs-2" class="StyledForm">
<div class="infodatabox"><div class='itgroup'>
<span class="taglabel">Gender:</span> Male<br/>
<span class="taglabel">Species:</span> Kangaroo<br/>
<span class="taglabel">Pronouns:</span> he/him<br/>
</div></div>
</div>
<img src="https://static.f-list.net/images/avatar/taiji.png" width="100" height="100"/>
<img src="https://static.f-list.net/images/avatar/alex roo.png"/>
</body></html>
''';

void main() {
  group('parseFListProfileLink', () {
    test('accepts profile links with and without www', () {
      expect(parseFListProfileLink('https://www.f-list.net/c/taiji'), 'taiji');
      expect(parseFListProfileLink('https://f-list.net/c/taiji/'), 'taiji');
      expect(
        parseFListProfileLink('https://www.f-list.net/c/sabrina%20lunus'),
        'sabrina lunus',
      );
      expect(
        parseFListProfileLink('https://www.f-list.net/c/stolas%20prince/'),
        'stolas prince',
      );
      expect(
        fListProfileUrl('stolas prince'),
        'https://www.f-list.net/c/stolas%20prince/',
      );
    });

    test('rejects anything that is not a profile link', () {
      expect(parseFListProfileLink(''), isNull);
      expect(parseFListProfileLink('not a link'), isNull);
      expect(parseFListProfileLink('https://www.f-list.net/c/'), isNull);
      expect(parseFListProfileLink('https://www.f-list.net/'), isNull);
      expect(parseFListProfileLink('https://example.com/c/taiji'), isNull);
    });

    test('builds the canonical profile URL', () {
      expect(
        fListProfileUrl('sabrina lunus'),
        'https://www.f-list.net/c/sabrina%20lunus/',
      );
    });
  });

  group('F-List search', () {
    test('parses contact results, avatars and next page', () {
      final page = parseFListSearchHtml('''
<html><body>
<header><a href="/c/header%20chrome">chrome</a></header>
<div class="result">
  <img src="https://static.f-list.net/images/avatar/taiji.png">
  <a href="/c/taiji">taiji</a>
</div>
<div class="result">
  <a href="https://www.f-list.net/c/sabrina%20lunus">Sabrina Lunus</a>
</div>
<a href="/search?page=2">Next</a>
</body></html>''');
      expect(page.results.map((r) => r.name), ['taiji', 'sabrina lunus']);
      expect(
        page.results[0].avatarUrl,
        'https://static.f-list.net/images/avatar/taiji.png',
      );
      expect(page.results[1].link, 'https://www.f-list.net/c/sabrina%20lunus/');
      expect(page.nextUrl, 'https://www.f-list.net/search?page=2');
    });

    test('builds the Name query like search.php', () {
      // HAR 2026-12-10: typing stolas in Name POSTs
      // query=(name: (stolas)) to searchCharacters2.json.
      expect(fListSearchQuery('stolas'), '(name: (stolas))');
      expect(fListSearchQuery('a:b(c)'), 'a:b(c)');
      expect(fListSearchQuery('(species: (owl))'), '(species: (owl))');
      // HAR flist-search-kink 2026-12-10.
      expect(
        fListSearchQuery('(custom_fetish: (Anthro Characters))'),
        '(custom_fetish: (Anthro Characters))',
      );
      expect(
        fListSearchQuery('kink:anthro_characters'),
        '(custom_fetish: (anthro characters))',
      );
      expect(
        fListSearchQuery('custom_fetish:(Anthro Characters)'),
        '(custom_fetish: (Anthro Characters))',
      );
    });

    test('search POSTs to searchCharacters2.json with session', () async {
      final List<RequestOptions> requests = [];
      final Dio dio = Dio()
        ..httpClientAdapter = _FakeAdapter((options) {
          requests.add(options);
          return _json({
            'listing': [
              {
                'id': '1234567',
                'name': 'Stolas Prince',
                'last_online': '2 hours ago',
                'properties': {'species': 'Owl', 'gender': 1},
              },
            ],
            'total': 25,
            'error': '',
          });
        });
      final page = await searchFListCharacters(
        'stolas',
        dio: dio,
        cookieHeader: 'session=test',
      );
      expect(page.results.map((r) => r.name), ['Stolas Prince']);
      expect(
        page.results.single.avatarUrl,
        'https://static.f-list.net/images/avatar/stolas%20prince.png',
      );
      expect(
        page.results.single.subtitle,
        'Species: Owl · Last Online: 2 hours ago',
      );
      expect(page.nextUrl, '$fListSearchEndpoint?offset=10');
      expect(requests.single.method, 'POST');
      expect(requests.single.uri.toString(), fListSearchEndpoint);
      expect(requests.single.headers['cookie'], contains('session=test'));
      expect(requests.single.data['offset'], '0');
      expect(requests.single.data['query'], '(name: (stolas))');
      expect(requests.single.data['online_days'], 'NaN');

      final page2 = await searchFListCharacters(
        'stolas',
        dio: dio,
        nextUrl: '$fListSearchEndpoint?offset=10',
        cookieHeader: 'session=test',
      );
      expect(requests.last.data['offset'], '10');
      expect(page2.nextUrl, '$fListSearchEndpoint?offset=20');
    });

    test('search reads PHP empty arrays without a cast error', () {
      // Okami, 2026-12-11: searching "stolas" died with
      // "type 'List<dynamic>' is not a subtype of type
      // 'Map<dynamic, dynamic>?' in type cast" — PHP serves
      // empty associative arrays as [] (properties/error).
      final page = parseFListSearchJson(
        '{"listing":[{"name":"Stolas","properties":[],"last_online":0},'
        '{"name":"Stolas Prince","properties":{"species":["Owl"]}}],'
        '"total":"2","error":[]}',
        offset: 0,
      );
      expect(page.results.map((r) => r.name), ['Stolas', 'Stolas Prince']);
      expect(page.results.first.subtitle, isNull);
      expect(page.results.last.subtitle, 'Species: Owl');
      expect(page.nextUrl, isNull);
      // Bare-list and map-shaped listings read the same way.
      expect(
        parseFListSearchJson([
          {'name': 'Stolas', 'properties': []},
        ], offset: 0).results.single.name,
        'Stolas',
      );
      expect(
        parseFListSearchJson({
          'listing': {
            '0': {'name': 'Stolas', 'properties': []},
          },
          'total': 1,
          'error': [],
        }, offset: 0).results.single.name,
        'Stolas',
      );
      // Unreadable answers are a readable exception, never
      // a raw cast/format error.
      expect(
        () => parseFListSearchJson('<html>nope</html>', offset: 0),
        throwsA(isA<CharacterProfileSyncException>()),
      );
      expect(
        () => parseFListSearchJson(42, offset: 0),
        throwsA(isA<CharacterProfileSyncException>()),
      );
    });

    test('search error from the site is surfaced', () {
      expect(
        () => parseFListSearchJson({
          'listing': [],
          'total': 0,
          'error': 'Bad query',
        }, offset: 0),
        throwsA(isA<CharacterProfileSyncException>()),
      );
    });
  });

  group('F-List character feeds', () {
    // HAR 2026-12-10: character_browse.php?type=newest|edited,
    // offset paging, 20 ListedCharacter rows per page.
    const String feedHtml =
        '<html><body>'
        '<a href="?offset=20&type=newest">Previous 20</a>'
        '<a href="c/stolas%20prince" class="ListedCharacter">'
        '<img src="https://static.f-list.net/images/avatar/'
        'stolas prince.png"/>'
        "<span class='ResultListingName'>Stolas Prince</span><br/>"
        "<span class='CharacterBrowseInfo'>"
        '<strong>Gender:</strong> Male</span>'
        "<span class='CharacterBrowseInfo'>"
        '<strong>Species:</strong> Owl</span>'
        '</a>'
        '<a href="?offset=60&type=newest">Next 20</a>'
        '</body></html>';

    test('feed URLs and allowlist match the HAR contract', () {
      expect(
        fListCharacterFeedUrl(FListCharacterFeed.created),
        'https://www.f-list.net/character_browse.php'
        '?offset=0&type=newest',
      );
      expect(
        fListCharacterFeedUrl(FListCharacterFeed.updated, offset: 40),
        'https://www.f-list.net/character_browse.php'
        '?offset=40&type=edited',
      );
      expect(
        fListCharacterFeedUrlAllowed(
          'https://www.f-list.net/character_browse.php'
          '?offset=60&type=newest',
          FListCharacterFeed.created,
        ),
        isTrue,
      );
      expect(
        fListCharacterFeedUrlAllowed(
          'https://www.f-list.net/character_browse.php'
          '?offset=60&type=edited',
          FListCharacterFeed.created,
        ),
        isFalse,
      );
      expect(
        fListCharacterFeedUrlAllowed(
          'https://example.com/character_browse.php'
          '?offset=0&type=newest',
          FListCharacterFeed.created,
        ),
        isFalse,
      );
    });

    test('parses ListedCharacter rows with browse info', () {
      final page = parseFListSearchHtml(
        feedHtml,
        baseUrl: fListCharacterFeedUrl(FListCharacterFeed.created, offset: 40),
      );
      expect(page.results.map((r) => r.name), ['stolas prince']);
      expect(page.results.single.subtitle, 'Gender: Male · Species: Owl');
      expect(
        page.nextUrl,
        'https://www.f-list.net/character_browse.php'
        '?offset=60&type=newest',
      );
    });

    test('fetch uses the saved session and same-feed next link', () async {
      final List<RequestOptions> requests = [];
      final Dio dio = Dio()
        ..httpClientAdapter = _FakeAdapter((options) {
          requests.add(options);
          return _html(feedHtml);
        });
      final page = await fetchFListCharacterFeed(
        FListCharacterFeed.created,
        dio: dio,
        cookieHeader: 'session=test',
      );
      expect(page.results.single.name, 'stolas prince');
      expect(
        requests.single.uri.toString(),
        fListCharacterFeedUrl(FListCharacterFeed.created),
      );
      expect(requests.single.headers['cookie'], contains('session=test'));
      expect(page.nextUrl, contains('offset=60'));
    });
    test('bookmarks use dedicated amount=50 contract', () async {
      // HARs 2026-12-10: dedicated bookmarks.php loads
      // getBookmarks.json?offset=N&amount=50; the profile
      // summary widget uses amount=20 on the same endpoint
      // with no extra fields.
      expect(
        fListCharacterFeedUrl(FListCharacterFeed.bookmarks),
        'https://www.f-list.net/json/getBookmarks.json'
        '?offset=0&amount=50',
      );
      expect(
        fListCharacterFeedUrlAllowed(
          fListCharacterFeedUrl(FListCharacterFeed.bookmarks, offset: 50),
          FListCharacterFeed.bookmarks,
        ),
        isTrue,
      );
      expect(
        fListCharacterFeedUrlAllowed(
          'https://www.f-list.net/json/getBookmarks.json'
          '?offset=0&amount=20',
          FListCharacterFeed.bookmarks,
        ),
        isFalse,
      );
      expect(
        fListCharacterFeedUrlAllowed(
          'https://example.com/json/getBookmarks.json'
          '?offset=0&amount=50',
          FListCharacterFeed.bookmarks,
        ),
        isFalse,
      );

      final List<RequestOptions> requests = [];
      final Dio dio = Dio()
        ..httpClientAdapter = _FakeAdapter((options) {
          requests.add(options);
          return _json({
            'characters': [
              {
                'character_id': '1234567',
                'name': 'Stolas Prince',
                'friendlyname': 'stolas prince',
              },
              {
                'character_id': '7654321',
                'name': 'Stolas Prince',
                'friendlyname': 'stolas prince',
              },
            ],
            'count': 2,
            'error': '',
          });
        });
      final page = await fetchFListCharacterFeed(
        FListCharacterFeed.bookmarks,
        dio: dio,
        cookieHeader: 'session=test',
      );
      expect(page.results.map((r) => r.name), ['Stolas Prince']);
      expect(
        page.results.single.avatarUrl,
        'https://static.f-list.net/images/avatar/stolas%20prince.png',
      );
      expect(
        page.results.single.link,
        'https://www.f-list.net/c/Stolas%20Prince/',
      );
      // count is this page's size, not a total: a short page
      // has no next page.
      expect(page.nextUrl, isNull);
      expect(requests.single.method, 'GET');
      expect(
        requests.single.uri.toString(),
        fListCharacterFeedUrl(FListCharacterFeed.bookmarks),
      );
      expect(requests.single.headers['cookie'], contains('session=test'));
      expect(
        requests.single.headers['Referer'],
        'https://www.f-list.net/bookmarks.php',
      );
    });

    test('bookmarks full page paginates and login error prompts session', () {
      final page = parseFListBookmarksJson({
        'characters': [
          for (int i = 0; i < fListBookmarksPageSize; i++)
            {
              'character_id': '$i',
              'name': 'Character $i',
              'friendlyname': 'character $i',
            },
        ],
        'count': fListBookmarksPageSize,
        'error': '',
      }, offset: 50);
      expect(page.results, hasLength(fListBookmarksPageSize));
      expect(
        page.nextUrl,
        fListCharacterFeedUrl(FListCharacterFeed.bookmarks, offset: 100),
      );
      expect(
        () => parseFListBookmarksJson({
          'characters': [],
          'count': 0,
          'error': 'You must be logged in.',
        }, offset: 0),
        throwsA(
          isA<CharacterProfileSyncException>().having(
            (e) => e.message,
            'message',
            contains('website session'),
          ),
        ),
      );
    });
  });

  group('F-List user profile', () {
    test('lists profile character plus same-user charbox rows', () {
      // HAR flist-open-user 2026-12-10: /c/<name> sidebar
      // #Character_InfoBox .charname/.Character_PageAvatar,
      // .charbox avatar+name links to the account's other
      // characters; guestbook CharacterLinks stay out.
      const String html = '''
<html><head><title>F-list - Main One</title></head><body>
<div id="Character_InfoBox">
 <span class="charname">Main One</span><br/>
 <div class="Character_PageAvatar">
 <img src="https://static.f-list.net/images/avatar/main one.png"
  width="100" height="100"/></div>
 <div class="statbox"><span class="taglabel">Gender</span>: Female<br/>
 <div class="charbox">
  <a href="/c/other one"><img
   src="https://static.f-list.net/images/avatar/other one.png"/>Other One</a><br/>
  <a href="/c/third"><img
   src="https://static.f-list.net/images/avatar/third.png"/>Third</a><br/>
  <a href="/c/main one">Main One</a>
 </div></div>
</div>
<div class="Character_GuestbookPost">
 <a class="ImageLink CharacterLink" href="/c/visitor">Visitor</a>
</div>
</body></html>
''';
      final results = parseFListUserCharactersHtml(html, name: 'main one');
      expect(results.map((r) => r.name), ['Main One', 'Other One', 'Third']);
      expect(results.first.subtitle, 'User profile character');
      expect(results[1].subtitle, 'Same user as Main One');
      expect(
        results[1].avatarUrl,
        'https://static.f-list.net/images/avatar/other%20one.png',
      );
      expect(results[1].link, 'https://www.f-list.net/c/Other%20One/');
    });
    test('your characters list parses ResultListing profile links', () {
      // HAR flist-my-characters 2026-12-10: character_list.php
      // a.ResultListing href=c/<name>; Create character shares
      // the class and must stay out.
      const String html = '''
<html><head><title>F-list - Your characters</title></head><body>
<h2>Your characters</h2>
<a href="c/Main One" class="ResultListing"><span>Main One</span><br /></a>
<a href="c/second" class="ResultListing"><span>Second</span><br /></a>
<a class="ResultListing" href="/character_create.php">Create character</a>
</body></html>
''';
      final results = parseFListMyCharactersHtml(html);
      expect(results.map((r) => r.name), ['Main One', 'Second']);
      expect(results.first.subtitle, 'Your character');
      expect(results.first.link, 'https://www.f-list.net/c/Main%20One/');
      expect(fListMyCharactersUrl, 'https://www.f-list.net/character_list.php');
    });
  });

  group('parseFListCharacterHtml', () {
    test('reads infotags, description and avatar', () {
      final CharacterProfileSyncResult result = parseFListCharacterHtml(
        _fListProfileHtml,
        'taiji',
      );
      expect(result.name, 'taiji');
      expect(result.source, 'f-list.net');
      expect(result.link, 'https://www.f-list.net/c/taiji/');
      expect(result.genderIdentity, 'Male');
      expect(result.species, 'Kangaroo');
      expect(result.sexuality, 'Pansexual');
      expect(result.pronouns, 'he/him');
      expect(
        result.description,
        'Hello there. My name is Taiji Zenfold.\n\n'
        "I come from a small tribe & I'm a kangaroo.",
      );
      expect(result.images, [
        const CharacterImage(
          kind: 'url',
          path: 'https://static.f-list.net/images/avatar/taiji.png',
        ),
      ]);
      expect(result.hasImportableFields, isTrue);
    });

    test('rejects the 18+ warning interstitial', () {
      expect(
        () => parseFListCharacterHtml(
          '<html><head><title>F-list - Warning</title></head><body>The page you are about to enter may contain adult material.</body></html>',
          'taiji',
        ),
        throwsA(
          isA<CharacterProfileSyncException>().having(
            (e) => e.message,
            'message',
            contains('warning'),
          ),
        ),
      );
    });

    test('rejects a 404 page', () {
      expect(
        () => parseFListCharacterHtml(
          '<html><head><title>F-list - Error 404</title></head></html>',
          'nosuchchar',
        ),
        throwsA(
          isA<CharacterProfileSyncException>().having(
            (e) => e.message,
            'message',
            contains('nosuchchar'),
          ),
        ),
      );
    });

    test('rejects a profile with no safe fields', () {
      expect(
        () => parseFListCharacterHtml(
          '<html><head><title>F-list - Empty</title></head><body><div id="tabs-1"></div></body></html>',
          'empty',
        ),
        throwsA(isA<CharacterProfileSyncException>()),
      );
    });

    test('full profile: BBCode blocks, images, columns, kinks', () {
      const String html = '''
<html><head><title>F-list - Never</title></head><body>
<span class="taglabel">Gender</span>: Male-Herm<br/>
<span class="taglabel">Species</span>: Goetia<br/>
<span class="taglabel">Apparent Age:</span> 38<br/>
<span class="taglabel">Build:</span> Thin<br/>
<span class="taglabel">Desired RP length:</span> No preference<br/>
<span class="taglabel">Dom/Sub Role:</span> Usually submissive<br/>
<span class="taglabel">Position:</span> Usually Bottom<br/>
<div id="tabs-1"><div class='FormattedBlock'>[center][b][color=blue]Stolas[/color][/b][/center]<br/>[img=4704888]StolasBel[/img]<br/>[collapse=Headcanons]General Facts<br/>- Loyal.[/collapse]</div></div>
<img src="https://static.f-list.net/images/avatar/never.png" width="100" height="100"/>
<img src="https://static.f-list.net/images/charimage/4704888.jpg"/>
<img src="https://static.f-list.net/images/charimage/111.jpg"/>
<div><div>Fave</div><ul><li>Drama</li><li>Rock Bottom</li></ul></div>
<div><div>Yes</div><ul><li>Hugs</li></ul></div>
<div><div>Maybe</div><ul><li>Rain</li></ul></div>
<div><div>No</div><ul><li>Disgrace</li></ul></div>
</body></html>''';
      final CharacterProfileSyncResult result = parseFListCharacterHtml(
        html,
        'never the problem',
      );
      expect(result.description, isNot(contains('[color')));
      expect(result.description, contains('Stolas'));
      expect(result.images.length, 3);
      expect(
        result.infoBlocks.any(
          (b) => b.type == JournalBlockType.heading && b.text == 'Headcanons',
        ),
        isTrue,
      );
      expect(
        result.infoBlocks.any((b) => b.type == JournalBlockType.image),
        isTrue,
      );
      expect(result.appearance, contains('Build: Thin'));
      expect(result.isRoleplay, isTrue);
      expect(result.roleplayBlocks, isNotEmpty);
      expect(result.isNsfw, isTrue);
      expect(result.nsfwFetishes, contains('Fave: Drama, Rock Bottom'));
      expect(result.kinks['Fave'], ['Drama', 'Rock Bottom']);
      expect(result.kinks['Yes'], ['Hugs']);
      expect(result.kinks['Maybe'], ['Rain']);
      expect(result.kinks['No'], ['Disgrace']);
      expect(result.nsfwAllowed, contains('Hugs'));
      expect(result.nsfwNotAllowed, 'Disgrace');
      final StudioCharacter applied = result.applyTo(
        StudioCharacter(name: 'x'),
      );
      expect(applied.infoBlocks, isNotEmpty);
      expect(applied.isNsfw, isTrue);
    });

    test('image URL shapes: relative, protocol-relative, escaped, probed', () {
      const String html = """
<html><head><title>F-list - Never</title></head><body>
<span class="taglabel">Species</span>: Goetia<br/>
<div id="tabs-1"><div class='FormattedBlock'>[img=4704888]StolasBel[/img]</div></div>
<img src="//static.f-list.net/images/avatar/never_the_problem.png"/>
<img data-src="/images/charimage/111.jpg"/>
<a href="http://static.f-list.net/images/charimage/222.png">x</a>
<script>var imgs=["https:\\/\\/static.f-list.net\\/images\\/charimage\\/333.gif"];</script>
</body></html>""";
      final CharacterProfileSyncResult result = parseFListCharacterHtml(
        html,
        'never the problem',
        extraImages: const [
          CharacterImage(
            kind: 'url',
            path: 'https://static.f-list.net/images/charimage/4704888.jpg',
          ),
        ],
      );
      final List<String> paths = [
        for (final CharacterImage image in result.images) image.path,
      ];
      expect(paths.first, contains('/images/avatar/never_the_problem.png'));
      expect(
        paths,
        contains('https://static.f-list.net/images/charimage/111.jpg'),
      );
      expect(
        paths,
        contains('https://static.f-list.net/images/charimage/222.png'),
      );
      expect(
        paths,
        contains('https://static.f-list.net/images/charimage/333.gif'),
      );
      expect(
        paths,
        contains('https://static.f-list.net/images/charimage/4704888.jpg'),
      );
      expect(
        result.infoBlocks.any((b) => b.type == JournalBlockType.image),
        isTrue,
      );
    });

    test('site chrome never imports as character images', () {
      const String html = """
<html><head><title>F-list - Never</title></head><body>
<img src="https://static.f-list.net/images/header/logo.png"/>
<img src="https://static.f-list.net/images/rta.png"/>
<img src="https://static.f-list.net/images/book.png"/>
<img src="https://static.f-list.net/images/avatar/someone_else.png"/>
<img src="https://static.f-list.net/images/avatar/never_the_problem.png"/>
<img src="https://static.f-list.net/images/charimage/999.jpg"/>
<div id="tabs-1"><div class='FormattedBlock'>Overview.</div></div>
</body></html>""";
      final CharacterProfileSyncResult result = parseFListCharacterHtml(
        html,
        'never the problem',
      );
      final List<String> paths = [
        for (final CharacterImage image in result.images) image.path,
      ];
      expect(paths, [
        'https://static.f-list.net/images/avatar/never_the_problem.png',
        'https://static.f-list.net/images/charimage/999.jpg',
      ]);
    });

    test('real fetish cells, charinline, colors, personality', () {
      // Structure from HAR character-open 2026-12-10: fetish
      // lists are td#Character_Fetishlist<Key> with an h3 and
      // a.Character_Fetish links; an empty No cell stays empty
      // even when other page text reads "No".
      const String html = """
<html><head><title>F-list - Never</title></head><body>
<span class="taglabel">Species</span>: Goetia<br/>
<span class="taglabel">Eye color:</span> Red<br/>
<span class="taglabel">Fur/scale/skin color:</span> Grey<br/>
<span class="taglabel">Personality:</span> Dramatic<br/>
<div id="tabs-1"><div class='FormattedBlock'>Overview.</div></div>
<img src="https://static.f-list.net/images/charinline/e4/da/abcdef0123.jpg"/>
<table><tr>
<td id="Character_FetishlistFave" class="Character_Fetishlist"><h3>Fave</h3><a class="Character_Fetish Character_CustomFetish">Drama</a><br/></td>
<td id="Character_FetishlistYes" class="Character_Fetishlist"><h3>Yes</h3><a class="Character_Fetish Character_ListedFetish">Hugs</a><br/></td>
<td id="Character_FetishlistMaybe" class="Character_Fetishlist"><h3>Maybe</h3><a class="Character_Fetish Character_CustomFetish">Rain</a><br/></td>
<td id="Character_FetishlistNo" class="Character_Fetishlist"><h3>No</h3></td>
</tr></table>
<div><div>No</div><ul><li>Not a kink list</li></ul></div>
</body></html>""";
      final CharacterProfileSyncResult result = parseFListCharacterHtml(
        html,
        'never the problem',
      );
      expect(result.nsfwFetishes, contains('Fave: Drama'));
      expect(result.nsfwFetishes, contains('Yes: Hugs'));
      expect(result.nsfwFetishes, contains('Maybe: Rain'));
      expect(result.nsfwFetishes, isNot(contains('Not a kink list')));
      expect(result.nsfwAllowed, 'Drama, Hugs');
      expect(result.nsfwNotAllowed, isEmpty);
      expect(result.appearance, contains('Eye color: Red'));
      expect(result.appearance, contains('Fur/scale/skin color: Grey'));
      expect(result.personality, 'Dramatic');
      expect(
        result.images.map((i) => i.path),
        contains(
          'https://static.f-list.net/images/charinline/e4/da/abcdef0123.jpg',
        ),
      );
    });

    test('bookmark state parses and toggle uses userTrack', () async {
      const String html = """
<html><head><title>F-list - Lola</title>
<meta name="csrf-token" content="test-csrf"/></head><body>
<span class="taglabel">Gender</span>: Female<br/>
<span class="taglabel">Orientation</span>: Straight<br/>
<div class="charactionmenu">
<a class="bookmarkadd" id="Character_PageAdd"
   onclick="FList.Character_track('4242');">Bookmark</a>
</div>
<div id="tabs-1"><div class='FormattedBlock'>Lola description.</div></div>
<table><tr>
<td id="Character_FetishlistFave"><h3>Fave</h3>
<a class="Character_Fetish">Drama</a><a class="Character_Fetish">drama</a></td>
</tr></table>
</body></html>""";
      final CharacterProfileSyncResult parsed = parseFListCharacterHtml(
        html,
        'lola',
      );
      expect(parsed.characterId, '4242');
      expect(parsed.isBookmarked, isFalse);
      expect(parsed.kinks['Fave'], ['Drama']);

      final List<RequestOptions> requests = [];
      final Dio dio = Dio()
        ..httpClientAdapter = _FakeAdapter((options) {
          requests.add(options);
          if (options.path.contains('userTrack')) {
            return _json({'error': '', 'state': 'yes', 'count': 3});
          }
          return _html(html);
        });
      final bool bookmarked = await toggleFListBookmark(
        'https://www.f-list.net/c/lola/',
        dio: dio,
      );
      expect(bookmarked, isTrue);
      final RequestOptions post = requests.last;
      expect(post.method, 'POST');
      expect(post.uri.path, '/json/userTrack.json');
      expect(post.data, {
        'dest_character_id': '4242',
        'csrf_token': 'test-csrf',
      });
      // HAR flist-bookmark-character: jQuery XHR shape.
      expect(post.headers['X-Requested-With'], 'XMLHttpRequest');
      expect(
        post.headers['accept'],
        'application/json, text/javascript, */*; q=0.01',
      );

      int profileGets = 0;
      final Dio cachedDio = Dio()
        ..httpClientAdapter = _FakeAdapter((options) {
          profileGets++;
          return _html(html);
        });
      final CharacterProfileSyncResult? first =
          await fetchFListCharacterProfileCached(
            'https://www.f-list.net/c/lola/',
            dio: cachedDio,
            identityId: 987654,
          );
      final CharacterProfileSyncResult? second =
          await fetchFListCharacterProfileCached(
            'https://www.f-list.net/c/lola/',
            dio: cachedDio,
            identityId: 987654,
          );
      expect(first?.description, 'Lola description.');
      expect(second?.description, 'Lola description.');
      expect(profileGets, 1);
    });

    test('kink text outside Fave/Yes/Maybe/No stays out', () {
      final CharacterProfileSyncResult result = parseFListCharacterHtml(
        _fListProfileHtml.replaceFirst(
          '</body>',
          '<div class="kinks">Favorite kink: something explicit</div></body>',
        ),
        'taiji',
      );
      expect(result.description, isNot(contains('kink')));
      expect(result.species, 'Kangaroo');
    });
  });

  group('CharacterProfileSyncResult.applyTo', () {
    test('fills only non-empty fields and appends new images', () {
      final StudioCharacter existing = StudioCharacter(
        name: 'Old name',
        species: 'Wolf',
        lore: 'Kept lore.',
        images: const [
          CharacterImage(kind: 'url', path: 'https://example.com/old.png'),
        ],
        tags: const ['wolf'],
      );
      final CharacterProfileSyncResult result = CharacterProfileSyncResult(
        name: 'Taiji',
        species: 'Kangaroo',
        description: 'A kangaroo.',
        genderIdentity: 'Male',
        images: [
          CharacterImage(
            kind: 'url',
            path: 'https://static.f-list.net/images/avatar/taiji.png',
          ),
          CharacterImage(kind: 'url', path: 'https://example.com/old.png'),
        ],
        tags: ['rp-tag'],
        source: 'f-list.net',
        link: 'https://www.f-list.net/c/taiji',
      );
      final StudioCharacter applied = result.applyTo(existing);
      expect(applied.name, 'Taiji');
      expect(applied.species, 'Kangaroo');
      expect(applied.description, 'A kangaroo.');
      expect(applied.genderIdentity, 'Male');
      // Empty in the result: kept from the character.
      expect(applied.lore, 'Kept lore.');
      // The avatar was appended; the duplicate URL was not.
      expect(applied.images.map((image) => image.path), [
        'https://example.com/old.png',
        'https://static.f-list.net/images/avatar/taiji.png',
      ]);
      // Roleplay tags are preview-only: never applied.
      expect(applied.tags, ['wolf']);
      // Applying the profile records where it came from, so
      // the character shows under F-List in the gallery filter.
      expect(applied.profileSource, 'f-list.net');
    });

    test('records a Wolfery profile as Wolfery', () {
      final CharacterProfileSyncResult result = CharacterProfileSyncResult(
        name: 'Muck',
        source: 'wolfery.com',
        link: '',
      );
      final StudioCharacter applied = result.applyTo(
        StudioCharacter(name: 'Old name'),
      );
      expect(applied.profileSource, 'wolfery.com');
    });
  });

  group('CharacterSource.of', () {
    test('maps the recorded profile origin, defaulting to Local', () {
      expect(
        CharacterSource.of(StudioCharacter(name: 'A')),
        CharacterSource.local,
      );
      expect(
        CharacterSource.of(
          StudioCharacter(name: 'B', profileSource: 'f-list.net'),
        ),
        CharacterSource.fList,
      );
      expect(
        CharacterSource.of(
          StudioCharacter(name: 'C', profileSource: 'wolfery.com'),
        ),
        CharacterSource.wolfery,
      );
      // The tag origin is not the profile origin: tags synced
      // from a publication link still leave the character Local.
      expect(
        CharacterSource.of(
          StudioCharacter(name: 'D', tagSource: 'derpibooru.org'),
        ),
        CharacterSource.local,
      );
      expect(
        CharacterSource.of(
          StudioCharacter(name: 'E', profileSource: 'derpibooru.org'),
        ),
        CharacterSource.local,
      );
    });
  });

  group('wolferyPasswordHash', () {
    test('matches the standard SHA-256 vectors', () {
      // SHA-256('') and SHA-256('abc'), base64-encoded.
      expect(
        wolferyPasswordHash(''),
        '47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=',
      );
      expect(
        wolferyPasswordHash('abc'),
        'ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=',
      );
    });

    test('keeps the trailing = padding', () {
      expect(wolferyPasswordHash('mysecret').endsWith('='), isTrue);
    });
  });

  group('parseWolferyPlayerModel', () {
    test('reads the own characters, skipping malformed entries', () {
      expect(
        parseWolferyPlayerModel({
          'chars': [
            {'id': 'c19f610t874d7outfco0', 'name': 'Okami'},
            {'id': 'c2', 'name': 'Taiji'},
            {'id': '', 'name': 'Nameless'},
            {'name': 'No id'},
            'not a map',
          ],
        }),
        [
          (id: 'c19f610t874d7outfco0', name: 'Okami'),
          (id: 'c2', name: 'Taiji'),
        ],
      );
      expect(parseWolferyPlayerModel({}), isEmpty);
    });
  });

  group('parseWolferyCharacterDetails', () {
    test('maps the details model, keeping an image rid unresolved', () {
      final CharacterProfileSyncResult result = parseWolferyCharacterDetails({
        'id': 'c19f610t874d7outfco0',
        'name': 'Okami',
        'gender': 'Female',
        'species': 'Wolf',
        'desc': 'A wolf, coyote and Japanese dragon.',
        'about': 'Loves drawing and indie rock.',
        'tags': ['furry', 'artist'],
        'avatar': '',
        'image': {'rid': 'core.char.img.abc123'},
        'idle': false,
        'state': 'awake',
      });
      expect(result.name, 'Okami');
      expect(result.source, 'wolfery.com');
      expect(result.link, '');
      expect(result.genderIdentity, 'Female');
      expect(result.species, 'Wolf');
      expect(result.description, 'A wolf, coyote and Japanese dragon.');
      expect(result.lore, 'Loves drawing and indie rock.');
      expect(result.tags, ['furry', 'artist']);
      expect(result.images, isEmpty);
      expect(result.imageRid, 'core.char.img.abc123');
      expect(result.hasImportableFields, isTrue);
    });

    test('imports a real avatar URL when the profile has one', () {
      final CharacterProfileSyncResult result = parseWolferyCharacterDetails({
        'name': 'Okami',
        'gender': '',
        'species': 'Wolf',
        'desc': '',
        'avatar': 'https://example.com/avatar.png',
      });
      expect(result.images, [
        const CharacterImage(
          kind: 'url',
          path: 'https://example.com/avatar.png',
        ),
      ]);
      expect(result.imageRid, isNull);
    });
  });

  group('WolferyResgateClient', () {
    late HttpServer server;
    late String url;

    // A fake Resgate server speaking just enough of the protocol
    // for the sync flow: auth, getPlayer, player get, details get.
    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      url = 'ws://127.0.0.1:${server.port}';
      server.listen((HttpRequest request) async {
        // The fake server socket lives until the server is closed
        // in tearDown.
        // ignore: close_sinks
        final WebSocket socket = await WebSocketTransformer.upgrade(request);
        socket.listen((dynamic data) {
          final Map<String, dynamic> message =
              jsonDecode(data as String) as Map<String, dynamic>;
          final int id = message['id'] as int;
          final String method = message['method'] as String;
          final Map<String, dynamic> params =
              (message['params'] as Map<String, dynamic>?) ?? {};
          Map<String, dynamic> reply;
          if (method == 'auth.auth.login') {
            if (params['pass'] == wolferyPasswordHash('correct')) {
              reply = {'id': id, 'result': <String, dynamic>{}};
            } else {
              reply = {
                'id': id,
                'error': {
                  'code': 'system.invalidAuth',
                  'message': 'Invalid login',
                },
              };
            }
          } else if (method == 'call.core.getPlayer') {
            reply = {
              'id': id,
              'result': {'rid': 'player.test1'},
            };
          } else {
            final String rid = method.substring('get.'.length);
            if (rid == 'player.test1') {
              reply = {
                'id': id,
                'result': {
                  'models': {
                    'player.test1': {
                      'chars': [
                        {'id': 'c1', 'name': 'Okami'},
                      ],
                    },
                  },
                },
              };
            } else if (rid == 'core.char.c1.details') {
              reply = {
                'id': id,
                'result': {
                  'models': {
                    'core.char.c1.details': {
                      'name': 'Okami',
                      'gender': 'Female',
                      'species': 'Wolf',
                      'desc': 'A wolf.',
                      'about': '',
                      'tags': <String>[],
                    },
                  },
                },
              };
            } else {
              reply = {
                'id': id,
                'error': {'code': 'system.notFound', 'message': 'No such'},
              };
            }
          }
          socket.add(jsonEncode(reply));
        });
      });
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test('lists own characters and reads details over Resgate', () async {
      final WolferyResgateClient client = WolferyResgateClient(url: url);
      await client.connect();
      await client.authenticateWithPassword(name: 'okami', password: 'correct');
      expect(await client.getOwnCharacters(), [(id: 'c1', name: 'Okami')]);
      final CharacterProfileSyncResult details = await client
          .getCharacterDetails('c1');
      expect(details.name, 'Okami');
      expect(details.species, 'Wolf');
      expect(details.description, 'A wolf.');
      await client.close();
    });

    test('a wrong password surfaces as a readable login error', () async {
      final WolferyResgateClient client = WolferyResgateClient(url: url);
      await client.connect();
      await expectLater(
        client.authenticateWithPassword(name: 'okami', password: 'wrong'),
        throwsA(
          isA<CharacterProfileSyncException>().having(
            (e) => e.message,
            'message',
            contains('log in'),
          ),
        ),
      );
      await client.close();
    });

    test('an unreachable server surfaces as a readable error', () async {
      final WolferyResgateClient client = WolferyResgateClient(
        url: 'ws://127.0.0.1:1',
      );
      await expectLater(
        client.connect(),
        throwsA(isA<CharacterProfileSyncException>()),
      );
    });
  });

  group('D&D Beyond', () {
    test('parses links and bare ids, rejects other hosts', () {
      expect(
        parseDndBeyondCharacterLink(
          'https://www.dndbeyond.com/characters/99611858',
        ),
        '99611858',
      );
      expect(
        parseDndBeyondCharacterLink('https://dndbeyond.com/characters/123/abc'),
        '123',
      );
      expect(parseDndBeyondCharacterLink('456'), '456');
      expect(
        parseDndBeyondCharacterLink('https://example.com/characters/1'),
        isNull,
      );
    });

    test('maps a public sheet to the character columns', () {
      final CharacterProfileSyncResult result = parseDndBeyondCharacterJson(
        <String, dynamic>{
          'id': 99611858,
          'name': 'Test Hero',
          'gender': 'Female',
          'age': 30,
          'alignmentId': 1,
          'race': {'fullName': 'Variant Human', 'baseName': 'Human'},
          'classes': [
            {
              'level': 5,
              'definition': {'name': 'Druid'},
              'subclassDefinition': {'name': 'Circle of the Moon'},
            },
          ],
          'background': {
            'definition': {'name': 'Sage'},
          },
          'stats': [
            {'id': 1, 'value': 8},
            {'id': 5, 'value': 15},
          ],
          'bonusStats': [
            {'id': 5, 'value': 1},
          ],
          'modifiers': {
            'class': [
              {'type': 'proficiency', 'subType': 'perception'},
              {'type': 'expertise', 'subType': 'nature'},
              {'type': 'proficiency', 'subType': 'light-armor'},
            ],
          },
          'currencies': {'gp': 326, 'sp': 0},
          'inventory': [
            {
              'quantity': 2,
              'definition': {'name': 'Spell Scroll'},
            },
          ],
          'feats': [
            {
              'definition': {'name': 'War Caster'},
            },
          ],
          'classSpells': [
            {
              'spells': [
                {
                  'definition': {'name': 'Guidance', 'level': 0},
                },
              ],
            },
          ],
          'traits': {'personalityTraits': 'Calm', 'ideals': 'Balance'},
          'notes': {
            'backstory': 'Born in the woods.',
            'allies': 'The circle',
            'enemies': 'The blight',
          },
          'decorations': {'avatarUrl': 'https://example.com/a.jpg'},
          'baseHitPoints': 40,
          'removedHitPoints': 5,
        },
      );
      expect(result.name, 'Test Hero');
      expect(result.species, 'Variant Human');
      expect(result.source, 'dndbeyond.com');
      expect(result.isRoleplay, isTrue);
      expect(result.roleplaySystem, 'D&D 5e');
      expect(result.roleplayCurrency, '326 gp');
      expect(result.roleplayAllies, 'The circle');
      expect(result.roleplayEnemies, 'The blight');
      expect(result.lore, 'Born in the woods.');
      expect(result.inventory, 'Spell Scroll ×2');
      expect(result.roleplaySkills.map((skill) => skill.name), [
        'Nature',
        'Perception',
      ]);
      expect(result.roleplaySkills.first.dice, 'd20');
      final String blocks = result.roleplayBlocks
          .map((block) => block.data['text'] ?? '')
          .join('\n');
      expect(blocks, contains('Druid 5 (Circle of the Moon)'));
      expect(blocks, contains('Wisdom 16'));
      expect(blocks, contains('War Caster'));
      expect(blocks, contains('Cantrip: Guidance'));
      final StudioCharacter applied = result.applyTo(
        StudioCharacter(name: 'Old'),
      );
      expect(applied.roleplaySystem, 'D&D 5e');
      expect(applied.profileSource, 'dndbeyond.com');
      expect(CharacterSource.of(applied), CharacterSource.dndBeyond);
    });

    test('private sheet data throws a readable error', () {
      expect(
        () => parseDndBeyondCharacterJson(const {}),
        throwsA(isA<CharacterProfileSyncException>()),
      );
    });
  });

  group('Kiln', () {
    test('parses shared links and bare ids, rejects other hosts', () {
      expect(
        parseKilnContentLink(
          'https://kilnrpg.com/en/charactersheet'
          '?contentID=lDBhyhcgVyvbiYgxfpHI&preview=true',
        ),
        'lDBhyhcgVyvbiYgxfpHI',
      );
      expect(
        parseKilnContentLink('lDBhyhcgVyvbiYgxfpHI'),
        'lDBhyhcgVyvbiYgxfpHI',
      );
      expect(
        parseKilnContentLink('https://example.com/?contentID=abc'),
        isNull,
      );
    });

    Map<String, dynamic> doc(Map<String, dynamic> fields) => {
      'fields': {
        for (final MapEntry<String, dynamic> e in fields.entries)
          e.key: switch (e.value) {
            String v => {'stringValue': v},
            bool v => {'booleanValue': v},
            num v => {'integerValue': '$v'},
            List v => {
              'arrayValue': {
                'values': [
                  for (final Object? item in v)
                    if (item is Map)
                      {
                        'mapValue': {
                          'fields': {
                            for (final MapEntry<dynamic, dynamic> f
                                in item.entries)
                              '${f.key}': f.value == null
                                  ? {'nullValue': null}
                                  : f.value is num
                                  ? {'integerValue': '${f.value}'}
                                  : {'stringValue': '${f.value}'},
                          },
                        },
                      }
                    else
                      {'stringValue': '$item'},
                ],
              },
            },
            _ => {'nullValue': null},
          },
      },
    };

    test('maps a public sheet to the character columns', () {
      final CharacterProfileSyncResult result = parseKilnContent(
        contentId: 'abc123',
        contentDocument: doc({
          'isPublic': true,
          'name': 'Kiln Hero',
          'contentName': 'Template',
          'description': 'A sheet',
          'gameName': 'the witcher',
          'mainData': [
            {'title': 'Race', 'value': 'Elf'},
            {'title': 'Profession', 'value': null},
          ],
          'money': [
            {'title': 'Couronnes', 'currentValue': 12},
          ],
          'gallery': ['https://example.com/g.jpg'],
        }),
        sheetDocuments: [
          doc({
            'name': 'Feuille de personnage',
            'modules': [
              {'type': 'valueboxes', 'title': 'Statistiques'},
            ],
          }),
        ],
        itemDocuments: [
          {
            'name': 'projects/x/documents/sheetContentItems/a/items/i1',
            ...doc({'name': 'Silver sword'}),
          },
        ],
        categoryDocuments: [
          doc({
            'name': 'Armes',
            'itemIDs': ['i1'],
          }),
        ],
      );
      expect(result.name, 'Kiln Hero');
      expect(result.species, 'Elf');
      expect(result.source, 'kilnrpg.com');
      expect(result.roleplaySystem, 'the witcher');
      expect(result.roleplayCurrency, '12 Couronnes');
      expect(result.appearance, contains('Race: Elf'));
      expect(result.inventory, contains('Silver sword'));
      expect(result.inventory, contains('Armes: Silver sword'));
      expect(result.images.single.path, 'https://example.com/g.jpg');
      expect(
        CharacterSource.of(result.applyTo(StudioCharacter(name: 'Old'))),
        CharacterSource.kiln,
      );
    });

    test('private content throws a readable error', () {
      expect(
        () => parseKilnContent(
          contentId: 'abc',
          contentDocument: doc({'isPublic': false, 'name': 'Secret'}),
        ),
        throwsA(isA<CharacterProfileSyncException>()),
      );
    });
  });
}

ResponseBody _json(Object body) => ResponseBody.fromString(
  jsonEncode(body),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

ResponseBody _html(String body) => ResponseBody.fromString(
  body,
  200,
  headers: {
    Headers.contentTypeHeader: ['text/html'],
  },
);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}
