import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1019 Inkbunny Children thumbnail: Okami 2026-12-25
/// Android, child tile warning until opened, then painted.
/// The synthetic child id never decoded (threshold 10^11).
void main() {
  test('§1019 real child id decodes, parent id does not', () {
    // Screenshot submission 4010487, child page 1.
    expect(inkbunnyPagePostId(4010487, 1), 4010487001);
    expect(inkbunnyDecodePagePostId(4010487001), (
      submissionId: 4010487,
      page: 1,
    ));
    expect(inkbunnyDecodePagePostId(4010487), isNull);
    expect(inkbunnyPagePostId(4010487, 0), 4010487);
  });

  test('§1019 child carries its own preview before opening', () {
    final List<Post> posts = inkbunnyPostsFromSubmission({
      'submission_id': '4010487',
      'username': 'WozWerth',
      'user_id': '1',
      'title': 'Holiday Bonding',
      'rating_name': 'Adult',
      'files': [
        {
          'submission_file_order': '0',
          'file_name': 'a.jpg',
          'thumbnail_url_medium': 'https://inkbunny.net/thumbnails/a.jpg',
          'file_url_full': 'https://inkbunny.net/files/a.jpg',
        },
        {
          'submission_file_order': '1',
          'file_name': 'b.jpg',
          'thumbnail_url_medium': 'https://inkbunny.net/thumbnails/b.jpg',
          'file_url_full': 'https://inkbunny.net/files/b.jpg',
        },
      ],
      'keywords': [
        {'keyword_name': 'dragon'},
      ],
    });
    expect(posts, hasLength(2));
    expect(posts.first.relationships.children, [4010487001]);
    expect(posts.last.id, 4010487001);
    expect(posts.last.preview, 'https://inkbunny.net/thumbnails/b.jpg');
    expect(posts.last.relationships.parentId, 4010487);
  });

  test('§1019 cub mature stays prohibited, cub safe kept', () {
    Post cub(String rating) => inkbunnyPostsFromSubmission({
      'submission_id': '4010487',
      'username': 'WozWerth',
      'user_id': '1',
      'title': 'cub',
      'rating_name': rating,
      'files': [
        {
          'submission_file_order': '0',
          'file_name': 'a.jpg',
          'thumbnail_url_medium': 'https://inkbunny.net/thumbnails/a.jpg',
        },
      ],
      'keywords': [
        {'keyword_name': 'cub'},
      ],
    }).first;
    expect(postIsProhibited(host: inkbunnyBaseUrl, post: cub('Adult')), isTrue);
    expect(
      postIsProhibited(host: inkbunnyBaseUrl, post: cub('Mature')),
      isTrue,
    );
    expect(
      postIsProhibited(host: inkbunnyBaseUrl, post: cub('General')),
      isFalse,
    );
  });
}
