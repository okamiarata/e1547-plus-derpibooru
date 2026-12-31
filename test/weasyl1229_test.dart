import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1229 (Okami 2026-12-30 15:49 CST, PC build
/// §1190–§1221): «Y tampoco funciona bien su scroll» —
/// Home cut off at «No more posts» (frontpage API has no
/// older cursor, page 2 empty), and the nextid parser took
/// the last href, which can be the SFW toggle link.
class _Adapter implements HttpClientAdapter {
  final List<Uri> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(options.uri);
    if (options.uri.path == '/search') {
      final bool older = options.uri.queryParameters['nextid'] == '50';
      final String body = older
          ? '<a href="/?sfw=1&nextid=50">SFW</a>'
                '<a href="/submission/41">a</a>'
                '<a href="/submission/40">b</a>'
          : '<a href="/?sfw=1&nextid=99">SFW</a>'
                '<a href="/submission/52">a</a>'
                '<a href="/submission/51">b</a>'
                '<a href="/search?find=submit&amp;nextid=50">'
                'Next (older)</a>';
      return ResponseBody.fromString(body, 200);
    }
    final int id = int.parse(options.uri.pathSegments[2]);
    return ResponseBody.fromString(
      jsonEncode({
        'submitid': id,
        'title': 'post $id',
        'owner_login': 'artist',
        'rating': 'general',
        'media': {
          'submission': [
            {'url': 'https://cdn.weasyl.com/$id.jpg'},
          ],
        },
      }),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('§1229 Weasyl scroll PC', () {
    test('nextid comes from the Next anchor, never the SFW link', () {
      final parsed = weasylSearchHtml(
        '<a href="/?sfw=1&nextid=99">SFW</a>'
        '<a href="/submission/52">a</a>'
        '<a href="/search?find=submit&amp;nextid=50">Next (older)</a>'
        '<a href="/?sfw=1&nextid=50">SFW</a>',
      );
      expect(parsed.ids, [52]);
      expect(parsed.nextId, 50);
      // No Next anchor: honest end, SFW nextid never counts.
      expect(
        weasylSearchHtml(
          '<a href="/?sfw=1&nextid=50">SFW</a>'
          '<a href="/submission/41">a</a>',
        ).nextId,
        isNull,
      );
    });

    test('browse pages older by nextid and ends honestly', () async {
      final adapter = _Adapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final first = await weasylBrowse(dio);
      expect(first.posts.map((post) => post.id), [52, 51]);
      expect(first.nextId, 50);
      final second = await weasylBrowse(dio, nextId: first.nextId);
      expect(second.posts.map((post) => post.id), [41, 40]);
      expect(second.nextId, isNull);
      expect(
        adapter.requests
            .where((uri) => uri.path == '/search')
            .map((uri) => uri.queryParameters['nextid']),
        [null, '50'],
      );
    });

    test('client Home walks browse with pending buffer', () {
      final String client = File(
        'lib/post/data/client.dart',
      ).readAsStringSync();
      expect(client, contains('weasylBrowse('));
      expect(client, contains('_weasylPending'));
      expect(client, contains('Weasyl leg=scroll'));
      final int home = client.indexOf("const String key = 'home';");
      expect(home, greaterThan(0));
      expect(
        client.substring(home, home + 600),
        isNot(contains('weasylFrontpage')),
      );
    });
  });
}
