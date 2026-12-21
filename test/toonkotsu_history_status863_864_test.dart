import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('§863 ToonKotsu History local (HAR)', () {
    test('codes newest first, deduped, capped, validated', () {
      var rows = toonkotsuHistoryCodesWith(const [], code: 'abcd1234');
      rows = toonkotsuHistoryCodesWith(rows, code: 'efgh5678');
      rows = toonkotsuHistoryCodesWith(rows, code: 'abcd1234');
      expect(rows, ['abcd1234', 'efgh5678']);
      expect(toonkotsuHistoryCodesWith(rows, code: 'bad code!'), rows);
      expect(toonkotsuIsMangaCode('w7hvv6paa'), isTrue);
      expect(toonkotsuIsMangaCode('x'), isFalse);
    });

    test('record persists in SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      toonkotsuHistoryResetForTest();
      await toonkotsuRecordHistoryCode('abcd1234');
      await toonkotsuRecordHistoryCode('efgh5678');
      expect(await toonkotsuHistoryCodes(), ['efgh5678', 'abcd1234']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(toonkotsuHistoryPrefsKey), [
        'efgh5678',
        'abcd1234',
      ]);
    });
  });

  group('§864 ToonKotsu Status/Library sync (HAR)', () {
    test('paused exists and site statuses map both ways', () {
      expect(
        ToonkotsuLibraryStatus.values,
        contains(ToonkotsuLibraryStatus.paused),
      );
      expect(ToonkotsuLibraryStatus.paused.label, 'Paused');
      expect(
        toonkotsuStatusFromSite('planned'),
        ToonkotsuLibraryStatus.planToRead,
      );
      expect(toonkotsuStatusFromSite('paused'), ToonkotsuLibraryStatus.paused);
      expect(toonkotsuSiteStatus(ToonkotsuLibraryStatus.planToRead), 'planned');
      expect(toonkotsuSiteStatus(ToonkotsuLibraryStatus.all), isNull);
      expect(toonkotsuStatusFromSite('bogus'), isNull);
    });

    test('account library doc merges, local liked survives', () {
      final local = toonkotsuLibraryRowsWith(
        const [],
        code: 'abcd1234',
        title: 'Local Title',
        liked: true,
      );
      final merged = toonkotsuLibraryRowsMergedWithAccount(local, {
        'abcd1234': {
          'id': 'abcd1234',
          'title': 'Account Title',
          'cover': 'https://img.toonkotsu.com/api/cover/abcd1234/x.jpg',
          'status': 'paused',
        },
        'efgh5678': {'id': 'efgh5678', 'title': 'Otra', 'status': 'planned'},
      });
      final rows = toonkotsuLibraryRows(merged);
      expect(rows, hasLength(2));
      final first = rows.firstWhere((r) => r.code == 'abcd1234');
      expect(first.status, ToonkotsuLibraryStatus.paused);
      expect(first.title, 'Account Title');
      expect(first.liked, isTrue);
      expect(
        toonkotsuLibraryRowsFor(ToonkotsuLibraryStatus.paused, merged),
        hasLength(1),
      );
      expect(
        toonkotsuLibraryRowsFor(ToonkotsuLibraryStatus.liked, merged),
        hasLength(1),
      );
    });

    test('pull posts sync rev 0 and merges docs', () async {
      final fake = _Fake(
        (_) => ResponseBody.fromString(
          jsonEncode({
            'accepted': <String, Object?>{},
            'docs': {
              'tk:library': {
                'rev': 16,
                'value': {
                  'abcd1234': {
                    'id': 'abcd1234',
                    'title': 'Serie',
                    'status': 'reading',
                  },
                },
              },
            },
            'refused': <Object?>[],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        ),
      );
      final dio = Dio()..httpClientAdapter = fake;
      final merged = await toonkotsuPullLibraryRows(
        dio,
        user: 'synthetic-user',
        localRows: const [],
      );
      expect(merged, isNotNull);
      expect(
        toonkotsuLibraryRows(merged!).single.status,
        ToonkotsuLibraryStatus.reading,
      );
      final request = fake.requests.single;
      expect(request.uri.toString(), 'https://toonkotsu.com/api/account/sync');
      expect(request.data, {
        'user': 'synthetic-user',
        'revs': {'tk:library': 0},
        'push': <String, Object?>{},
      });
    });

    test('pull failure keeps local (null)', () async {
      final fake = _Fake((_) => ResponseBody.fromString('no', 503));
      final dio = Dio()..httpClientAdapter = fake;
      expect(
        await toonkotsuPullLibraryRows(
          dio,
          user: 'synthetic-user',
          localRows: const [],
        ),
        isNull,
      );
      expect(
        await toonkotsuPullLibraryRows(dio, user: '', localRows: const []),
        isNull,
      );
    });
  });
}
