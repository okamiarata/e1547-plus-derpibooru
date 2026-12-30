import 'package:e1547/post/data/custom_hosts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1197 continuation source before next, far away', () {
    final String filler = 'x' * 6000;
    final String html =
        '{"source":{"from":"browse","query":{"sort":"newest"}}}$filler'
        '{"next":{"page":2,"asOf":"2026-12-30T00:00:00.000Z"}}';
    final ArtistAlleyContinuation? c = artistAlleyContinuationFromText(html);
    expect(c?.page, 2);
    expect(c?.source['from'], 'browse');
  });

  test('§1197 continuation asOf before page, rail skipped', () {
    const String html =
        '{"next":{"asOf":"2026-12-30T00:00:00.000Z","page":2},'
        '"source":{"from":"fresh","query":{}}}'
        '{"source":{"from":"browse","query":{"sort":"newest"}}}';
    final ArtistAlleyContinuation? c = artistAlleyContinuationFromText(html);
    expect(c?.page, 2);
    expect(c?.asOf, '2026-12-30T00:00:00.000Z');
    expect(c?.source['from'], 'browse');
  });

  test('§1197 rebuild replays earlier pages marking seen', () async {
    ArtistAlleyContinuation cont(int page) => ArtistAlleyContinuation(
      page: page,
      asOf: '2026-12-30T00:00:00.000Z',
      source: const {'from': 'browse', 'query': {}},
    );
    final Set<int> seen = {};
    final ArtistAlleyContinuation? rebuilt =
        await artistAlleyRebuildContinuation(
          pageNumber: 3,
          fetchFirstPage: () async => (ids: [1, 2], next: cont(2)),
          fetchNextPage: (cursor) async =>
              (ids: [3, 4], next: cont(cursor.page + 1)),
          onReplayedIds: seen.addAll,
        );
    expect(rebuilt?.page, 3);
    expect(seen, {1, 2, 3, 4});
  });

  test('§1197 rebuild honest end when replay stops', () async {
    final ArtistAlleyContinuation? rebuilt =
        await artistAlleyRebuildContinuation(
          pageNumber: 2,
          fetchFirstPage: () async => (ids: [1], next: null),
          fetchNextPage: (cursor) async => (ids: const <int>[], next: null),
          onReplayedIds: (_) {},
        );
    expect(rebuilt, isNull);
  });
}
