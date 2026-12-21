import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fake implements HttpClientAdapter {
  _Fake(this.handler);
  final ResponseBody Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(_Fake fake) => Dio()..httpClientAdapter = fake;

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

StreamingSource _anikoto({String secret = ''}) => StreamingSource(
  name: 'Anikoto',
  kind: StreamingSourceKind.anikoto,
  baseUrl: 'https://anikoto.cz',
  secret: secret,
);

StreamingSource _anipm({String secret = ''}) => StreamingSource(
  name: 'AniPM',
  kind: StreamingSourceKind.anipm,
  baseUrl: 'https://anipm.pk',
  secret: secret,
);

const String _roomsHtml = '''
<div class="w2g-item live"><a class="inner" href="/watch2gether/123">
<div class="poster"><img src="https://cdn.example/poster.jpg"></div>
<div class="anime info"><div class="name">Anime Uno</div>
<div class="meta">EP 3 · Subbed · 24m</div></div>
<div class="time"><span>Live now</span></div>
<div class="room info"><div class="name">hosta</div></div>
<div class="room avatar"><div class="avatar"><img src="https://cdn.example/a.png"></div></div>
</a></div>
<div class="w2g-item ended"><a class="inner" href="/watch2gether/124">
<div class="poster"><img src="https://cdn.example/p2.jpg"></div>
<div class="anime info"><div class="name">Anime Dos</div>
<div class="meta">EP 1 · Dubbed</div></div>
<div class="time"><span>Ended</span></div>
<div class="room info"><div class="name">hostb</div></div>
</a></div>
''';

void main() {
  group('§859 Anikoto Watch2gether', () {
    test('room cards parse status/host/meta', () {
      final entries = parseAnikotoWatchRooms(_roomsHtml, _anikoto());
      expect(entries, hasLength(2));
      expect(entries.first.url, 'https://anikoto.cz/watch2gether/123');
      expect(entries.first.isLive, isTrue);
      expect(entries.first.author, 'hosta');
      expect(entries.first.category, contains('Live now'));
      expect(entries.last.isLive, isFalse);
    });

    test('browse fetches /watch2gether?page= guest', () async {
      final fake = _Fake((_) => _html(_roomsHtml));
      final entries = await browseStreamingDefinedSection(
        _anikoto(),
        StreamingBrowseMode.watch2gether,
        dio: _dio(fake),
        page: 2,
      );
      expect(entries, hasLength(2));
      expect(
        fake.requests.single.uri.toString(),
        'https://anikoto.cz/watch2gether?page=2',
      );
    });

    test('my rooms without session is honest sign-in error', () async {
      expect(
        () => fetchAnikotoWatchRooms(_anikoto(), variant: 'myRooms'),
        throwsStateError,
      );
    });

    test('create url from watch slug only', () {
      expect(
        anikotoWatchRoomCreateUrl(
          'https://anikototv.bz/watch/serie-x/ep-3?type=sub',
        ),
        'https://anikoto.cz/watch2gether/create/serie-x',
      );
      expect(
        anikotoWatchRoomCreateUrl('https://anikoto.cz/watch2gether/9'),
        isNull,
      );
      expect(anikotoWatchRoomCreateUrl('https://example.com/watch/x'), isNull);
    });
  });

  group('§860 AniPM Watch Together', () {
    test('rooms parse code/host/members/adult', () {
      final entries = parseAniPmWatchRooms({
        'rooms': [
          {
            'code': 'abc123',
            'name': 'Sala de prueba',
            'title': {
              'title': 'Anime Tres',
              'cover': '/covers/x.jpg',
              'adult': true,
            },
            'episode': 5,
            'lang': 'sub',
            'playing': true,
            'members': 3,
            'hostName': 'hostc',
            'hostAvatar': '/avatars/c.png',
            'locked': true,
          },
        ],
      }, _anipm());
      expect(entries, hasLength(1));
      expect(entries.single.url, 'https://anipm.pk/watch-together/abc123');
      expect(entries.single.isLive, isTrue);
      expect(entries.single.nsfw, isTrue);
      expect(entries.single.category, contains('3 watching'));
      expect(entries.single.thumbnailUrl, 'https://anipm.pk/covers/x.jpg');
    });

    test('join code accepts bare code and pasted link only', () {
      expect(aniPmWatchRoomCodeFromInput('abc123'), 'abc123');
      expect(
        aniPmWatchRoomCodeFromInput('https://anipm.pk/watch-together/abc123'),
        'abc123',
      );
      expect(aniPmWatchRoomCodeFromInput('https://example.com/x'), isNull);
      expect(aniPmWatchRoomCodeFromInput(''), isNull);
      expect(aniPmWatchRoomCodeFromInput('con espacios!'), isNull);
    });

    test('create posts anilistId resolved from series', () async {
      final fake = _Fake((options) {
        if (options.uri.path.contains('/api/anime/series/')) {
          return _json({'anilistId': 999});
        }
        return _json({'code': 'nueva1'});
      });
      final url = await createAniPmWatchRoom(
        _anipm(secret: 'session=synthetic'),
        seriesId: '42',
        episode: 7,
        dio: _dio(fake),
      );
      expect(url, 'https://anipm.pk/watch-together/nueva1');
      final post = fake.requests.last;
      expect(post.method, 'POST');
      expect(post.uri.path, '/api/watch/rooms');
      expect(post.data, {
        'anilistId': '999',
        'episode': 7,
        'lang': 'sub',
        'isPublic': true,
      });
    });

    test('create without session refuses honestly', () async {
      expect(
        () => createAniPmWatchRoom(_anipm(), seriesId: '42', episode: 1),
        throwsStateError,
      );
    });
  });

  group('§859/§860 room viewer', () {
    test('room urls are embed, never episode-isolated', () {
      for (final url in [
        'https://anikoto.cz/watch2gether/123',
        'https://anikoto.cz/watch2gether/create/serie-x',
        'https://anipm.pk/watch-together/abc123',
      ]) {
        expect(isWatchRoomUrl(url), isTrue, reason: url);
        expect(isEmbedPlayerUrl(url), isTrue, reason: url);
        expect(isEpisodePageUrl(url), isFalse, reason: url);
        expect(episodePlayerIsolationJs(url), isNull, reason: url);
      }
      expect(isWatchRoomUrl('https://anikoto.cz/watch2gether'), isFalse);
      expect(isWatchRoomUrl('https://anipm.pk/watch-together'), isFalse);
    });
  });

  group('§861 AniPM Weekly', () {
    final data = {
      'items': [
        {
          'id': 2,
          'routeId': 'serie-b-2',
          'title': 'Serie B',
          'poster': '/p/b.jpg',
          'kind': 'dub',
          'episode': 4,
          'airingAt': 1798005600000,
          'adult': false,
        },
        {
          'id': 1,
          'routeId': 'serie-a-1',
          'title': 'Serie A',
          'poster': 'https://cdn.example/a.jpg',
          'kind': 'sub',
          'episode': 9,
          'airingAt': 1797919200000,
          'adult': true,
          'delayed': true,
        },
      ],
    };

    test('weekly sorts by airing and folders the series', () {
      final entries = parseAniPmWeekly(data, _anipm());
      expect(entries.map((e) => e.title), ['Serie A', 'Serie B']);
      expect(entries.first.isFolder, isTrue);
      expect(entries.first.url, 'https://anipm.pk/anime/serie-a-1');
      expect(entries.first.category, contains('EP 9'));
      expect(entries.first.category, contains('Delayed'));
      expect(entries.first.nsfw, isTrue);
    });

    test('weekly sub/dub filter', () {
      expect(parseAniPmWeekly(data, _anipm(), variant: 'sub'), hasLength(1));
      expect(
        parseAniPmWeekly(data, _anipm(), variant: 'dub').single.title,
        'Serie B',
      );
    });

    test('weekly reads airing-week api', () async {
      final fake = _Fake((_) => _json(data));
      final entries = await browseStreamingDefinedSection(
        _anipm(),
        StreamingBrowseMode.weekly,
        dio: _dio(fake),
      );
      expect(entries, hasLength(2));
      expect(
        fake.requests.single.uri.toString(),
        'https://anipm.pk/api/anime/airing-week',
      );
    });
  });

  group('§862 Anikoto Weekly', () {
    const card =
        '<a class="sc-card" href="https://anikototv.bz/watch/serie-x/ep-12?type=sub" '
        'data-type="sub" data-tip="77"><img src="https://cdn.example/x.jpg">'
        '<span class="sc-tt"><div class="sc-name d-title">Serie X</div>'
        '<div class="sc-meta"><span class="sc-tg sub">SUB</span>'
        '<span class="sc-ep">Episode 12</span></div></span></a>';

    test('schedule card carries day label', () {
      final entries = parseAnikotoSchedule(
        card,
        _anikoto(),
        dayLabel: 'Tue 22 Dec',
      );
      expect(entries.single.category, 'Tue 22 Dec · Episode 12 · SUB');
      expect(entries.single.url, 'https://anikoto.cz/watch/serie-x');
      expect(entries.single.isFolder, isTrue);
    });

    test('weekly reads every day of the week strip', () async {
      final fake = _Fake((options) {
        if (options.uri.path == '/ajax/schedule/page') {
          return _json({
            'result':
                '<div class="sc-day on today" data-time="100" '
                'data-label="Mon 21 Dec"></div>'
                '<div class="sc-day" data-time="200" '
                'data-label="Tue 22 Dec"></div>$card',
          });
        }
        return _json({'result': card});
      });
      final entries = await browseStreamingDefinedSection(
        _anikoto(),
        StreamingBrowseMode.weekly,
        dio: _dio(fake),
      );
      expect(entries, hasLength(2));
      expect(entries.first.category, contains('Mon 21 Dec'));
      expect(entries.last.category, contains('Tue 22 Dec'));
      expect(
        fake.requests.map((r) => r.uri.path),
        contains('/ajax/schedule/page/date'),
      );
    });
  });
}
