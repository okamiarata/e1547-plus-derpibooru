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

    test('discovers the site search form without guessing', () {
      final form = fListSearchForm('''
<html><body>
<form action="/find" method="post" id="character-search">
  <input type="text" name="search">
  <input type="submit" value="Search">
</form>
<form action="/login" method="post">
  <input type="text" name="name">
  <input type="password" name="password">
</form>
</body></html>''');
      expect(form?.action, 'https://www.f-list.net/find');
      expect(form?.method, 'post');
      expect(form?.field, 'search');
      expect(
        fListSearchForm('<form action="/login"><input name="name"></form>'),
        isNull,
      );
    });
    test('advanced search.php form keeps defaults and query field', () {
      final form = fListSearchForm(
        '<form action="search.php" method="post"> '
        '<input type="hidden" name="token" value="abc"> '
        '<label for="charname">Character name</label> '
        '<input type="text" id="charname" name="character_name"> '
        '<input type="text" name="species"> '
        '<select name="gender"><option value="">Any</option> '
        '<option value="male" selected>Male</option></select> '
        '<input type="checkbox" name="online" value="1" checked> '
        '<input type="submit" value="Search"></form>',
        baseUrl: fListSearchUrl,
      );
      expect(form?.action, fListSearchUrl);
      expect(form?.method, 'post');
      expect(form?.field, 'character_name');
      expect(form?.fields['token'], 'abc');
      expect(form?.fields.containsKey('gender'), isFalse);
      expect(form?.fields.containsKey('online'), isFalse);
    });

    test('search runs on search.php with the saved session', () async {
      final List<RequestOptions> requests = [];
      final Dio dio = Dio()
        ..httpClientAdapter = _FakeAdapter((options) {
          requests.add(options);
          if (options.method == 'GET') {
            return _html(
              '<form action="search.php" method="post"> '
              '<input type="hidden" name="token" value="abc"> '
              '<input type="text" name="character_name"> '
              '<input type="submit" value="Search"></form>',
            );
          }
          return _html('<div><a href="/c/stolas">Stolas</a></div>');
        });
      final page = await searchFListCharacters(
        'stolas',
        dio: dio,
        cookieHeader: 'session=test',
      );
      expect(page.results.map((r) => r.name), ['stolas']);
      expect(requests.first.uri.toString(), fListSearchUrl);
      expect(requests.first.headers['cookie'], contains('session=test'));
      expect(requests.last.method, 'POST');
      expect(requests.last.data['character_name'], 'stolas');
      expect(requests.last.data['token'], 'abc');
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
