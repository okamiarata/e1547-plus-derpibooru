import 'package:e1547/app/data/link.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// Inkbunny guest Gallery tests (§209). Fixtures are synthetic
/// shapes from the documented official API fields; nothing here
/// touches the live site.
void main() {
  setUpAll(initializeTestApp);

  group('host, preset and links', () {
    test('preset is Furry and guest-only shaped', () {
      final SourcePreset preset = sourcePresets.singleWhere(
        (preset) => preset.name == 'Inkbunny',
      );
      expect(preset.host, 'https://inkbunny.net');
      expect(preset.isInkbunny, isTrue);
      expect(sourceCategoryForHost(preset.host), SourceCategory.furry);
      expect(isInkbunnyHost('https://www.inkbunny.net'), isTrue);
      expect(isInkbunnyHost('https://inkbunny.net.evil.example'), isFalse);
    });

    test('parses post, user, pool, search and favorites links', () {
      expect(parseInkbunnyLink('https://inkbunny.net/s/12345')?.postId, 12345);
      expect(
        parseInkbunnyLink('https://inkbunny.net/some_artist')?.username,
        'some_artist',
      );
      expect(
        parseInkbunnyLink(
          'https://inkbunny.net/poolview_process.php?pool_id=77',
        )?.poolId,
        77,
      );
      expect(
        parseInkbunnyLink(
          'https://inkbunny.net/submissionsviewall.php?mode=search&text=red+panda',
        )?.searchText,
        'red panda',
      );
      expect(
        parseInkbunnyLink(
          'https://inkbunny.net/userfavorites_process.php?favs_user_id=42',
        )?.favsUserId,
        42,
      );
      expect(parseInkbunnyLink('https://example.com/s/1'), isNull);
    });

    test('app link parser resolves Inkbunny post and pool', () {
      const E621LinkParser parser = E621LinkParser();
      final Link? post = parser.parse('https://inkbunny.net/s/12345');
      expect(post?.type, LinkType.post);
      expect(post?.id, 12345);
      expect(post?.host, 'https://inkbunny.net');
      final Link? pool = parser.parse(
        'https://inkbunny.net/poolview_process.php?pool_id=77',
      );
      expect(pool?.type, LinkType.pool);
      expect(pool?.id, 77);
    });
  });

  group('query translation', () {
    test('keywords, artist, rating, exclusion and type stay local-safe', () {
      final InkbunnySearchQuery query = inkbunnySearchQuery(
        'red_panda user:some_artist rating:s -sketch type:image',
      );
      expect(query.text, 'red panda');
      expect(query.username, 'some_artist');
      expect(query.rating, 's');
      expect(query.excludedTags, contains('sketch'));
      expect(query.types, containsAll(<int>[1, 2, 3, 4, 5, 13, 14]));
    });

    test('pool and numeric favorites map to API fields', () {
      expect(inkbunnySearchQuery('pool:77').poolId, 77);
      expect(inkbunnySearchQuery('pool:77').orderBy, 'pool_order');
      expect(inkbunnySearchQuery('fav:42').favsUserId, 42);
      expect(
        () => inkbunnySearchQuery('fav:some_artist'),
        throwsA(isA<InkbunnyException>()),
      );
    });
  });

  Map<String, dynamic> submission({
    int typeId = 1,
    String typeName = 'Picture/Pinup',
    String ratingName = 'General',
    List<Map<String, dynamic>>? keywords,
    List<Map<String, dynamic>>? files,
    String title = 'A title',
    String description = 'A description',
    bool guestBlock = false,
  }) => {
    'submission_id': '12345',
    'username': 'some_artist',
    'user_id': '42',
    'create_datetime': '2026-12-01 10:00:00',
    'title': title,
    'description': description,
    'rating_name': ratingName,
    'submission_type_id': '$typeId',
    'type_name': typeName,
    'guest_block': guestBlock ? '1' : '0',
    'keywords':
        keywords ??
        [
          {'keyword_id': '1', 'keyword_name': 'Red Panda'},
        ],
    'files':
        files ??
        [
          {
            'file_id': '1',
            'file_name': 'art.png',
            'file_url_full': 'https://inkbunny.net/files/art.png',
            'file_url_screen': 'https://inkbunny.net/files/art_screen.png',
            'thumbnail_url_medium': 'https://inkbunny.net/files/art_med.png',
            'full_size_x': '1000',
            'full_size_y': '800',
            'mimetype': 'image/png',
            'submission_file_order': '0',
          },
        ],
  };

  group('parser', () {
    test('multi-file submission becomes parent and children', () {
      final List<Post> posts = inkbunnyPostsFromSubmission(
        submission(
          files: [
            {
              'file_name': 'page2.png',
              'file_url_full': 'https://inkbunny.net/files/page2.png',
              'submission_file_order': '1',
            },
            {
              'file_name': 'page1.png',
              'file_url_full': 'https://inkbunny.net/files/page1.png',
              'submission_file_order': '0',
            },
          ],
        ),
      );
      expect(posts, hasLength(2));
      expect(posts.first.id, 12345);
      expect(posts.first.file, contains('page1'));
      expect(posts.last.id, 12345 * 1000 + 1);
      expect(posts.last.relationships.parentId, 12345);
      expect(posts.first.tags['general'], contains('red_panda'));
    });

    test('private files kept bare so no sid is persisted (§256)', () {
      final List<Post> posts = inkbunnyPostsFromSubmission(
        submission(
          files: [
            {
              'file_name': 'art.png',
              'file_url_full':
                  'https://inkbunny.net/private_files/art.png?sid=secret',
              'file_url_screen': 'https://inkbunny.net/files/art_screen.png',
              'submission_file_order': '0',
            },
          ],
        ),
      );
      expect(posts.single.file, 'https://inkbunny.net/private_files/art.png');
      expect(posts.single.file, isNot(contains('sid=')));
    });

    test('writing, music, video and flash get reader extensions', () {
      expect(
        inkbunnyPostsFromSubmission(
          submission(typeId: 12, typeName: 'Writing Document'),
        ).single.ext,
        'txt',
      );
      expect(
        inkbunnyPostsFromSubmission(
          submission(typeId: 10, typeName: 'Music Single Track'),
        ).single.ext,
        'mp3',
      );
      expect(
        inkbunnyPostsFromSubmission(
          submission(typeId: 9, typeName: 'Video Animation/3D/CGI'),
        ).single.ext,
        'mp4',
      );
      expect(
        inkbunnyPostsFromSubmission(
          submission(typeId: 6, typeName: 'Shockwave/Flash Animation'),
        ).single.ext,
        'swf',
      );
    });

    test('rating mapping and guest-blocked skip', () {
      expect(
        inkbunnyPostsFromSubmission(
          submission(ratingName: 'Sexual'),
        ).single.rating,
        Rating.e,
      );
      expect(
        inkbunnyPostsFromSubmission(
          submission(ratingName: 'Nudity'),
        ).single.rating,
        Rating.q,
      );
      expect(
        inkbunnyPostsFromSubmission(submission(guestBlock: true)),
        isEmpty,
      );
    });
  });

  group('hard prohibition', () {
    test('sexual minor signal is blocked, safe is kept', () {
      final Post blocked = inkbunnyPostsFromSubmission(
        submission(
          ratingName: 'Sexual',
          keywords: [
            {'keyword_id': '1', 'keyword_name': 'underage'},
          ],
        ),
      ).single;
      expect(
        postIsProhibited(host: 'https://inkbunny.net', post: blocked),
        isTrue,
      );
      final Post safe = inkbunnyPostsFromSubmission(
        submission(
          keywords: [
            {'keyword_id': '1', 'keyword_name': 'underage'},
          ],
        ),
      ).single;
      expect(
        postIsProhibited(host: 'https://inkbunny.net', post: safe),
        isFalse,
      );
    });
  });
}
