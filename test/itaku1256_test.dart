import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1256 (Okami 2026-12-30 19:26 CST,
/// https://itaku.ee/home/users): Itaku artist
/// search like Pawchive's.
class _Adapter implements HttpClientAdapter {
  final List<String> paths = [];
  final List<Map<String, dynamic>> queries = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.uri.path);
    queries.add(options.queryParameters);
    final Object body = options.uri.path == '/api/user_profiles/'
        ? {
            'links': {'next': 'https://itaku.ee/api/user_profiles/?page=2'},
            'results': [
              {
                'owner': 1,
                'owner_username': 'wolfartist',
                'displayname': 'Wolf Artist',
                'avatar_md': 'https://itaku.ee/a.jpg',
                'you_follow': true,
              },
              {
                'owner': 2,
                'owner_username': 'catdrawer',
                'displayname': 'Cat Drawer',
              },
            ],
          }
        : {
            'owner': 3,
            'owner_username': 'exactname',
            'displayname': 'Exact Name',
            'avatar_sm': '/media/e.jpg',
          };
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('browse reads proven profiles list, no invented search param',
      () async {
    final _Adapter adapter = _Adapter();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final ItakuArtistsResult page = await itakuArtistsBrowse(dio);
    expect(adapter.paths, ['/api/user_profiles/']);
    expect(adapter.queries.single['ordering'], '-date_added');
    expect(adapter.queries.single.containsKey('search'), isFalse);
    expect(page.hasNext, isTrue);
    expect(page.artists.map((a) => a.username), ['wolfartist', 'catdrawer']);
    expect(page.artists.first.youFollow, isTrue);
  });

  test('exact username search + local filter', () async {
    final _Adapter adapter = _Adapter();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final ItakuFollow? artist = await itakuArtistByUsername(dio, '@exactname');
    expect(adapter.paths, ['/api/user_profiles/exactname/']);
    expect(artist?.displayName, 'Exact Name');
    expect(artist?.avatarUrl, 'https://itaku.ee/media/e.jpg');
    final List<ItakuFollow> rows = [
      const ItakuFollow(username: 'wolfartist', displayName: 'Wolf Artist'),
      const ItakuFollow(username: 'catdrawer', displayName: 'Cat Drawer'),
    ];
    expect(itakuFilterArtists(rows, 'WOLF').single.username, 'wolfartist');
    expect(itakuFilterArtists(rows, '@cat').single.username, 'catdrawer');
    expect(itakuFilterArtists(rows, ''), rows);
  });

  test('artists destination only for Itaku, contacts page wired', () {
    final String nav = File('lib/app/data/navigation.dart').readAsStringSync();
    expect(nav, contains("path: '/itaku/artists'"));
    expect(nav, contains('ItakuArtistsPage'));
    expect(nav, contains("'/itaku/artists' => 7"));
    final String page = File(
      'lib/post/widget/search/itaku_artists.dart',
    ).readAsStringSync();
    expect(page, contains('CircleAvatar'));
    expect(page, contains('Search artists'));
    expect(page, contains('UserLoadingPage.name'));
  });
}
