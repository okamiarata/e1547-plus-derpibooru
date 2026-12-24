import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §965 (Okami 2026-12-24 HARs): PawPalz feed API,
/// account like, per-user categories and profiles.
void main() {
  test('§965 feed json parses media, text, author, like target', () {
    final List<Post> posts = pawpalzPostsFromFeedJson([
      {
        'id': 39612,
        'type_id': 'photo_set',
        'item_type': 'photo_set',
        'like_type_id': 'photo_set',
        'like_item_id': 7888,
        'status': 'merry eve',
        'is_liked': true,
        'creation_date': '2026-12-24T17:58:40.000000Z',
        'url': 'https://www.pawpalz.us/feed/39612',
        'user': {'id': 209, 'user_name': 'someone'},
        'statistic': {'total_like': 3, 'total_comment': 1},
        'embed_object': {
          'photos': [
            {
              'image': {'origin': 'https://www.pawpalz.us/storage/a.jpg'},
            },
          ],
        },
      },
      {
        'id': 39613,
        'type_id': 'activity_post',
        'like_type_id': 'activity_post',
        'like_item_id': 22405,
        'status': 'I love you alll',
        'is_liked': false,
        'url': 'https://www.pawpalz.us/feed/39613',
        'user': {'id': 210, 'user_name': 'other'},
        'statistic': {'total_like': 1, 'total_comment': 0},
        'embed_object': null,
      },
    ]);
    expect(posts.length, 2);
    expect(posts.first.preview, contains('a.jpg'));
    expect(posts.first.isFavorited, isTrue);
    expect(posts.first.uploaderName, 'someone');
    expect(posts.first.rating, Rating.q); // 18+ source, never Safe
    expect(pawpalzLikeTargetForPost(posts.first.id), (
      type: 'photo_set',
      itemId: 7888,
    ));
    expect(posts.last.ext, 'txt');
    expect(posts.last.description, 'I love you alll');
  });

  test('§965 category json parses photo/video, categories map', () {
    final List<Post> photos = pawpalzPostsFromCategoryJson([
      {
        'id': 15162,
        'title': 'pic',
        'is_liked': false,
        'is_nsfw': true,
        'image': {'origin': 'https://www.pawpalz.us/storage/p.jpg'},
        'link': '/photo/15162/x',
        'user': {'id': 209, 'user_name': 'someone'},
        'statistic': {'total_like': 2, 'total_comment': 0},
      },
    ], 'photo');
    expect(photos.single.rating, Rating.e);
    expect(photos.single.sources.single, contains('/photo/15162/'));
    final List<Post> videos = pawpalzPostsFromCategoryJson([
      {
        'id': 608,
        'title': 'vid',
        'destination': 'https://www.pawpalz.us/storage/video/v.mp4',
        'image': {'origin': 'https://www.pawpalz.us/storage/v.jpg'},
        'link': '/video/play/608/x',
        'user': {'id': 209, 'user_name': 'someone'},
        'statistic': {'total_like': 0, 'total_comment': 0},
      },
    ], 'video');
    expect(videos.single.ext, 'mp4');
    expect(videos.single.file, contains('.mp4'));
    // Proven per-user category endpoints from the HARs.
    expect(pawpalzProfileCategories['photo']!.path, 'photo');
    expect(pawpalzProfileCategories['live_video']!.path, 'live-video');
    expect(pawpalzProfileCategories['music']!.path, 'music/song');
    expect(pawpalzProfileCategories['forum']!.path, 'forum-thread');
  });

  test('§965 profile summary and xsrf header from session cookie', () {
    final String summary = pawpalzProfileSummary({
      'display_name': 'Someone',
      'summary': 'hello',
      'email': 'never-shown@example.com',
      'statistic': {
        'total_friend': 4,
        'total_follower': 5,
        'total_following': 6,
      },
      'profile_menu_settings': {'photo': true, 'video': true, 'poll': false},
    });
    expect(summary, contains('Someone'));
    expect(summary, contains('4 friends'));
    expect(summary, contains('photo'));
    expect(summary, isNot(contains('never-shown')));
    expect(
      pawpalzXsrfTokenFromHeaders({'Cookie': 'a=1; XSRF-TOKEN=abc%3D; b=2'}),
      'abc=',
    );
    final Map<String, String> headers = pawpalzApiHeaders({
      'Cookie': 'XSRF-TOKEN=tok',
    }, now: DateTime.utc(2026, 12, 24));
    expect(headers['x-xsrf-token'], 'tok');
    expect(headers['x-date'], contains('Dec 24 2026')); // §974 JS shape
    // Heart shows: like syncs with the account now.
    expect(supportsPostFavorite('https://www.pawpalz.us'), isTrue);
  });
}
