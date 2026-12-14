import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

Post _post(int id, int day, {Rating rating = Rating.s}) => Post(
  id: id,
  file: null,
  sample: null,
  preview: null,
  width: 400,
  height: 400,
  ext: 'jpg',
  size: 0,
  variants: null,
  tags: const {
    'general': ['art'],
  },
  uploaderId: 0,
  uploaderName: 'artist',
  createdAt: DateTime.utc(2026, 12, day),
  updatedAt: null,
  score: 0,
  vote: null,
  isDeleted: false,
  rating: rating,
  favCount: 0,
  isFavorited: false,
  commentCount: 0,
  description: '',
  sources: const [],
  pools: const [],
  relationships: const Relationships(
    parentId: null,
    hasChildren: false,
    hasActiveChildren: false,
    children: [],
  ),
);

void main() {
  test('§341 aggregates follows galleries newest first, deduped', () async {
    final Map<String, List<WeasylGalleryPage>> pages = {
      'a': [
        (posts: [_post(1, 10), _post(2, 8)], nextId: 2),
        (posts: [_post(2, 8), _post(3, 5)], nextId: null),
      ],
      'b': [
        (
          posts: [
            _post(4, 9),
            _post(5, 9, rating: Rating.e),
          ],
          nextId: null,
        ),
      ],
      'broken': [],
    };
    final Map<String, int> calls = {};
    final aggregator = WeasylFollowedAggregator(
      follows: const ['a', 'b', 'broken'],
      fetchGallery: (username, nextId) async {
        if (username == 'broken') throw const WeasylException('down');
        final int index = calls[username] = (calls[username] ?? 0) + 1;
        return pages[username]![index - 1];
      },
      // NSFW off: explicit never enters the buffer.
      visible: (post) => post.rating == Rating.s,
    );
    final List<Post> first = await aggregator.page(1, 2);
    expect(first.map((post) => post.id), [1, 4]);
    expect(aggregator.failures, {'broken'});
    final List<Post> second = await aggregator.page(2, 2);
    expect(second.map((post) => post.id), [2, 3]);
    expect(await aggregator.page(3, 2), isEmpty);
  });

  test('§341 total failure throws honestly, empty follows is empty', () async {
    final failing = WeasylFollowedAggregator(
      follows: const ['x'],
      fetchGallery: (username, nextId) async =>
          throw const WeasylException('down'),
      visible: (post) => true,
    );
    await expectLater(failing.page(1, 10), throwsA(isA<WeasylException>()));
    final empty = WeasylFollowedAggregator(
      follows: const [],
      fetchGallery: (username, nextId) async =>
          (posts: const <Post>[], nextId: null),
      visible: (post) => true,
    );
    expect(await empty.page(1, 10), isEmpty);
  });

  test('§342 FANBOX like is one-way, no unlike invented', () {
    expect(
      fanboxLikeOneWayMessage,
      "Liked on FANBOX — FANBOX doesn't allow removing likes",
    );
  });
}
