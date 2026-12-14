import 'dart:convert';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../_support/posts.dart';

LocalPostBookmark record({
  required String host,
  required int id,
  Rating rating = Rating.s,
  String artist = 'some_artist',
  DateTime? at,
  List<String> general = const ['dragon'],
}) => LocalPostBookmark(
  host: host,
  url: 'https://$host/posts/$id',
  bookmarkedAt: at ?? DateTime.utc(2026, 12, 13),
  post: samplePost(
    id: id,
    rating: rating,
    tags: {
      'artist': [artist],
      'general': general,
    },
  ).copyWith(description: 'A dragon nap'),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('§323 toggle persists locally and round-trips the post', () async {
    SharedPreferences.setMockInitialValues({});
    final LocalPostBookmarks store = LocalPostBookmarks.instance;
    store.seedForTest(const []);
    final Post post = samplePost(id: 42);
    expect(
      await store.toggle(
        post: post,
        host: 'https://www.e621.net',
        url: 'https://e621.net/posts/42',
      ),
      isTrue,
    );
    expect(store.isBookmarked(host: 'e621.net', postId: 42), isTrue);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<String> saved =
        prefs.getStringList('localPostBookmarks.v1') ?? const [];
    expect(saved, hasLength(1));
    final LocalPostBookmark? restored = LocalPostBookmark.fromJson(
      jsonDecode(saved.first),
    );
    expect(restored?.host, 'e621.net');
    expect(restored?.post.id, 42);
    expect(
      await store.toggle(
        post: post,
        host: 'e621.net',
        url: 'https://e621.net/posts/42',
      ),
      isFalse,
    );
    expect(store.isBookmarked(host: 'e621.net', postId: 42), isFalse);
  });

  test('§323 filter: source scope, NSFW off, search and sort', () {
    final List<LocalPostBookmark> records = [
      record(host: 'e621.net', id: 1, at: DateTime.utc(2026, 12, 1)),
      record(
        host: 'e621.net',
        id: 2,
        rating: Rating.e,
        artist: 'other_artist',
        at: DateTime.utc(2026, 12, 3),
      ),
      record(host: 'derpibooru.org', id: 3, at: DateTime.utc(2026, 12, 2)),
    ];
    expect(
      LocalPostBookmarks.filterRecords(
        records,
        host: 'www.e621.net',
      ).map((r) => r.post.id),
      [2, 1],
    );
    expect(
      LocalPostBookmarks.filterRecords(
        records,
        host: 'e621.net',
        nsfwHidden: true,
      ).map((r) => r.post.id),
      [1],
    );
    expect(
      LocalPostBookmarks.filterRecords(
        records,
        query: 'dragon other',
      ).map((r) => r.post.id),
      [2],
    );
    expect(
      LocalPostBookmarks.filterRecords(
        records,
        sort: LocalBookmarkSort.oldest,
      ).map((r) => r.post.id),
      [1, 3, 2],
    );
    expect(records.first.title, 'A dragon nap');
    expect(records.first.artist, 'some_artist');
  });

  test('§334 Inkbunny cub mature bookmark never paints or saves', () async {
    final LocalPostBookmark blocked = record(
      host: 'inkbunny.net',
      id: 9,
      rating: Rating.q,
      general: const ['cub', 'mature'],
    );
    final LocalPostBookmark safeCub = record(
      host: 'inkbunny.net',
      id: 10,
      general: const ['cub'],
    );
    expect(
      LocalPostBookmarks.filterRecords([
        blocked,
        safeCub,
      ]).map((r) => r.post.id),
      [10],
    );
    SharedPreferences.setMockInitialValues({});
    final LocalPostBookmarks store = LocalPostBookmarks.instance;
    store.seedForTest(const []);
    expect(
      await store.toggle(
        post: blocked.post,
        host: 'https://inkbunny.net',
        url: blocked.url,
      ),
      isFalse,
    );
    expect(store.isBookmarked(host: 'inkbunny.net', postId: 9), isFalse);
  });
}
