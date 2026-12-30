import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1169 (Okami 2026-12-29 23:32 CST, PC): after
/// reconnecting Itaku, scroll stopped loading images.
/// Reconnect builds a fresh client with no cursor while
/// the grid asks page N>1; client replays earlier pages
/// to rebuild cursor (see _searchItaku). This pins the
/// cursor chain that replay depends on.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);
  final Future<Object?> Function(RequestOptions) handler;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final Object? data = await handler(options);
    return ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _row(int id) => {
  'id': id,
  'owner_username': 'fox',
  'maturity_rating': 'SFW',
  'date_added': '2026-12-13T00:00:00Z',
  'image': 'https://itaku.ee/$id.jpg',
  'image_sm': 'https://itaku.ee/${id}_sm.jpg',
  'tags': [
    {'name': 'fox'},
    {'name': 'wolf'},
  ],
};

void main() {
  test('cursor chain pages forward without repeats', () async {
    final List<String?> seenCursors = [];
    final Dio dio = Dio()
      ..httpClientAdapter = _Adapter((options) async {
        final String? cursor = options.uri.queryParameters['cursor'];
        seenCursors.add(cursor);
        return switch (cursor) {
          null => {
            'results': [_row(1), _row(2)],
            'links': {
              'next': 'https://itaku.ee/api/galleries/images/?cursor=c2',
            },
          },
          'c2' => {
            'results': [_row(3), _row(4)],
            'links': {'next': null},
          },
          _ => {
            'results': [],
            'links': {'next': null},
          },
        };
      });
    // §1192: All is a composite images+text merge; pin
    // the single-leg cursor chain on the Image chip.
    final first = await itakuSearchPage(dio, itakuSearchQuery('type:image'));
    expect(first.posts.map((p) => p.id), [1, 2]);
    expect(first.nextCursor, 'c2');
    final second = await itakuSearchPage(
      dio,
      itakuSearchQuery('type:image'),
      cursor: first.nextCursor,
    );
    expect(second.posts.map((p) => p.id), [3, 4]);
    expect(second.nextCursor, isNull);
    expect(seenCursors, [null, 'c2']);
  });
}
