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
      // §335: fav:<username> resolves via the artist page.
      expect(
        inkbunnySearchQuery('fav:some_artist').favsUsername,
        'some_artist',
      );
      expect(inkbunnySearchQuery('inkbunny:unread').unread, isTrue);
      final InkbunnySearchQuery phrase = inkbunnySearchQuery(
        '"legoshi and jack"',
      );
      expect(phrase.exactPhrase, isTrue);
      expect(phrase.text, 'legoshi and jack');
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

    test('§503 latest/noncustom variants fill preview/sample/file', () {
      final Map<String, dynamic> sub = submission(
        files: [
          {
            'file_name': 'art.png',
            'thumbnail_url_medium': 'false',
            'thumbnail_url_large_noncustom':
                'https://inkbunny.net/thumbnails/large/art_noncustom.jpg',
            'submission_file_order': '0',
          },
        ],
      );
      sub['latest_thumbnail_url_medium'] =
          'https://inkbunny.net/private_files/thumb.jpg?sid=secret';
      sub['latest_file_url_screen'] =
          'https://inkbunny.net/private_files/screen.jpg?sid=secret';
      sub['latest_file_url_full'] =
          'https://inkbunny.net/private_files/full.jpg?sid=secret';
      final Post post = inkbunnyPostsFromSubmission(sub).single;
      // Public noncustom thumb wins over private latest thumb.
      expect(post.preview, contains('art_noncustom'));
      expect(post.sample, 'https://inkbunny.net/private_files/screen.jpg');
      expect(post.file, 'https://inkbunny.net/private_files/full.jpg');
    });

    test('§503 signed sid wins and refresh mints a fresh one', () async {
      registerInkbunnyMediaSid(null);
      const String bare = 'https://inkbunny.net/private_files/a.jpg';
      expect(inkbunnyMediaSidMissing(bare), isTrue);
      registerInkbunnyMediaSid('GUEST');
      registerInkbunnyMediaSid('SIGNED', signedIn: true);
      registerInkbunnyMediaSid('GUEST2');
      expect(resolveMediaUrl(bare), '$bare?sid=SIGNED');
      registerInkbunnyMediaSid(
        null,
        signedIn: true,
        refresher: () async => 'FRESH',
      );
      expect(await refreshInkbunnyMediaSid(force: true), isTrue);
      expect(resolveMediaUrl(bare), '$bare?sid=FRESH');
      registerInkbunnyMediaSid(null);
    });

    test('§659 cache key follows sid generation, never the sid', () {
      registerInkbunnyMediaSid(null);
      const String bare = 'https://inkbunny.net/private_files/a.jpg';
      final String noSid = mediaCacheKeyForUrl(bare);
      registerInkbunnyMediaSid('GUEST-A');
      final String guest = mediaCacheKeyForUrl(bare);
      registerInkbunnyMediaSid('GUEST-B');
      final String fresh = mediaCacheKeyForUrl(bare);
      expect(guest, isNot(noSid));
      expect(fresh, isNot(guest));
      expect(fresh, isNot(contains('GUEST')));
      expect(
        mediaCacheKeyForUrl('https://example.com/a.jpg'),
        'https://example.com/a.jpg',
      );
      registerInkbunnyMediaSid(null);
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

    test('§334 cub + mature/adult blocked, safe cub kept', () {
      for (final String ratingName in ['Mature', 'Nudity', 'Adult', 'Sexual']) {
        for (final String keyword in ['cub', 'cubs', 'cub_art']) {
          final Post post = inkbunnyPostsFromSubmission(
            submission(
              ratingName: ratingName,
              keywords: [
                {'keyword_id': '1', 'keyword_name': keyword},
              ],
            ),
          ).single;
          expect(
            postIsProhibited(host: 'https://inkbunny.net', post: post),
            isTrue,
            reason: '$ratingName + $keyword',
          );
        }
      }
      final Post safeCub = inkbunnyPostsFromSubmission(
        submission(
          keywords: [
            {'keyword_id': '1', 'keyword_name': 'cub'},
          ],
        ),
      ).single;
      expect(safeCub.rating, Rating.s);
      expect(
        postIsProhibited(host: 'https://inkbunny.net', post: safeCub),
        isFalse,
      );
      // Raw-signal path used by Downloads rows (§334).
      expect(
        prohibitedSignals(
          host: 'inkbunny.net',
          tags: const ['cub', 'mature'],
          rating: Rating.q,
        ),
        isTrue,
      );
      expect(
        prohibitedSignals(
          host: 'inkbunny.net',
          tags: const ['cub'],
          rating: Rating.s,
        ),
        isFalse,
      );
    });
  });
  group('§335 website session, watch, fav, members', () {
    const String signedPage =
        "<a href='/submissionsunread_process.php'>new</a>"
        "<input type='hidden' id='general-global_token' "
        "value='tok123' />"
        "<a href=\"/okamiarata\">me</a>";
    test('capture ready needs cookie + signed proof', () {
      expect(
        inkbunnyCaptureSessionReady(
          cookies: const {'session': 'x'},
          pageHtml: signedPage,
          expectedUsername: 'okamiarata',
        ),
        isTrue,
      );
      expect(
        inkbunnyCaptureSessionReady(
          cookies: const {'session': 'x'},
          pageHtml: '<html>guest</html>',
          expectedUsername: 'okamiarata',
        ),
        isFalse,
      );
      expect(
        inkbunnyCaptureSessionReady(cookies: const {}, pageHtml: signedPage),
        isFalse,
      );
      expect(hasInkbunnySession(const {'Cookie': 'session=x'}), isTrue);
      expect(hasInkbunnySession(const {'Cookie': 'cf_clearance=x'}), isFalse);
    });

    test('watch/fav/token/own-id parsers match HAR shapes', () {
      const String watching =
          "<span id='unwatch_button' style=' padding-left: 16px;'>"
          "<span id='watch_button' user_id='143167' "
          "style='display: none;' class='watch_linktext'>+ Watch</span>"
          "<span id='fav_block_remove' style='display: inline;'>x</span>"
          "<input id='general-global_token' value='tok123' />";
      expect(inkbunnyWatchState(watching)?.userId, 143167);
      expect(inkbunnyWatchState(watching)?.watching, isTrue);
      expect(inkbunnyFavState(watching), isTrue);
      expect(inkbunnyPageToken(watching), 'tok123');
      const String notWatching =
          "<span id='unwatch_button' style='display: none;'>"
          "<span id='watch_button' user_id='42' style=''>+ Watch</span>"
          "<span id='fav_block_remove' style='display: none;'>x</span>";
      expect(inkbunnyWatchState(notWatching)?.watching, isFalse);
      expect(inkbunnyFavState(notWatching), isFalse);
      expect(inkbunnyFavState('<html></html>'), isNull);
      expect(
        inkbunnyOwnUserId("<input name='user_id' value='1210446' />"),
        1210446,
      );
      expect(inkbunnyWriteConfirmed('/*-secure- {"success":"yes"} */'), isTrue);
      expect(inkbunnyWriteConfirmed('{"success":"no"}'), isFalse);
    });

    test('members rows parse avatar + name, exclude self', () {
      const String html =
          "<img src='https://tx.ib.metapix.net/usericons/tiny/1/"
          "1_artist_one_icon.jpg' />"
          '<span class="widget_userNameSmall">'
          '<a class="widget_userNameSmall" href="/artist_one">'
          'artist_one</a></span>'
          '<a class="widget_userNameSmall" href="/okamiarata">'
          'okamiarata</a>';
      final List<InkbunnyFollow> members = inkbunnyMembersHtml(
        html,
        exclude: 'okamiarata',
      );
      expect(members, hasLength(1));
      expect(members.single.username, 'artist_one');
      expect(members.single.avatarUrl, contains('artist_one'));
    });

    test('journal links resolve to the artist', () {
      expect(
        parseInkbunnyLink('https://inkbunny.net/journals/Atrolux')?.username,
        'Atrolux',
      );
      expect(
        parseInkbunnyLink(
          'https://inkbunny.net/j/585422-Atrolux-shedding',
        )?.username,
        'Atrolux',
      );
    });

    test('followed section is Post Updates listing', () {
      final FollowedSection section = followedSectionForHost(
        'https://inkbunny.net',
      );
      expect(section.kind, FollowedSectionKind.listing);
      expect(section.tags, 'inkbunny:unread');
    });
  });
}
