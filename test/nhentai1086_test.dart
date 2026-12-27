import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _WallAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      'walled',
      403,
      headers: {
        Headers.contentTypeHeader: ['text/plain'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('§1086 guest fallback really leaves the saved cookie home', () async {
    final adapter = _WallAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    websiteJsonFetcher = null;
    await expectLater(
      nhentaiDetail(dio, 675238, cookie: 'session=redacted'),
      throwsA(isA<NhentaiException>()),
    );
    // Signed leg carries the explicit cookie; the guest
    // leg carries the strip marker and no cookie header,
    // so the Dio interceptor removes the base-header
    // cookie too (§1016 pattern, wired for nhentai).
    expect(adapter.requests.first.headers['Cookie'], isNotNull);
    final guest = adapter.requests[1];
    expect(guest.extra[danbooruGuestRetryExtra], isTrue);
    expect(guest.headers['Cookie'], isNull);
    final String dioSource = File(
      'lib/client/data/dio.dart',
    ).readAsStringSync();
    expect(dioSource, contains('isNhentaiHost(identity.host)) {'));
    expect(dioSource, contains('danbooruGuestRetryExtra'));
  });

  test('§1086 hidden leg loads detail info when Dio is walled', () async {
    final adapter = _WallAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    websiteJsonFetcher =
        ({required pageUrl, required url, headers = const {}}) async {
          expect(pageUrl, contains('/g/675239/'));
          expect(url, contains('/api/v2/galleries/675239'));
          return jsonEncode({
            'id': 675239,
            'title': {'english': 'Hidden Detail'},
            'cover': {'path': 'galleries/1/cover.webp', 'width': 350},
            'tags': [
              {'type': 'artist', 'name': 'some artist'},
              {'type': 'tag', 'name': 'full color'},
            ],
            'pages': [
              {'number': 1, 'path': 'galleries/1/1.webp'},
            ],
          });
        };
    addTearDown(() => websiteJsonFetcher = null);
    final detail = await nhentaiDetail(dio, 675239, cookie: 'session=x');
    expect(detail.post.uploaderName, 'some artist');
    expect(detail.post.allTags, isNotEmpty);
    expect(detail.pages, hasLength(1));
    expect(isNhentaiPartialPost(detail.post), isFalse);
  });

  test('§1086 list card never overwrites known detail', () {
    final detail = parseNhentaiDetail({
      'id': 675240,
      'title': {'english': 'Known'},
      'tags': [
        {'type': 'artist', 'name': 'known artist'},
      ],
      'pages': [
        {'number': 1, 'path': 'galleries/2/1.webp'},
      ],
    });
    parseNhentaiList({
      'result': [
        {'id': 675240, 'english_title': 'Known', 'tag_ids': []},
      ],
    });
    expect(nhentaiKnownPost(675240)!.uploaderName, 'known artist');
    expect(nhentaiKnownPost(675240), same(detail.post));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('!isNhentaiPartialPost(known)'));
  });
}
