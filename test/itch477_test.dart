import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed_recommendations.dart';
import 'package:e1547/studio/data/task6.dart';
import 'package:e1547/studio/widget/playlist.dart';
import 'package:e1547/studio/widget/save_to_resources.dart';
import 'package:e1547/topic/topic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§477 itch.io login queries', () {
    test('fav, feed and collection tokens', () {
      expect(itchSearchQuery('fav:me').kind, ItchQueryKind.favorites);
      expect(itchSearchQuery('itch:feed').kind, ItchQueryKind.feed);
      final ItchSearchQuery collection = itchSearchQuery('collection:42');
      expect(collection.kind, ItchQueryKind.collection);
      expect(collection.collectionId, 42);
      expect(itchSearchQuery('pool:7').collectionId, 7);
    });

    test('capture readiness needs signed-in proof', () {
      expect(
        itchCaptureSessionReady(
          cookies: const {'itchio': 'x'},
          pageHtml: '<a href="/my-feed">Feed</a>',
          expectedUsername: 'okamiarata',
        ),
        isFalse,
      );
      expect(
        itchCaptureSessionReady(
          cookies: const {'itchio': 'x'},
          pageHtml:
              '<a href="/my-feed">Feed</a>'
              '<a href="https://okamiarata.itch.io">me</a>',
          expectedUsername: 'okamiarata',
        ),
        isTrue,
      );
      expect(
        itchCaptureSessionReady(
          cookies: const {'itchio': 'x'},
          pageHtml: '<form action="/login"></form>',
          pageUrl: 'https://itch.io/login',
        ),
        isFalse,
      );
    });

    test('collection + api game parsing, favorites title', () {
      final ItchCollection? fav = itchCollectionFromJson({
        'id': 9,
        'title': 'Favorites',
        'url': 'https://itch.io/c/9/favorites',
        'games_count': 3,
        'private': false,
        'has_game': true,
      });
      expect(fav?.isFavorites, isTrue);
      expect(fav?.hasGame, isTrue);
      final Post? post = itchPostFromApiGame({
        'id': 123,
        'title': 'Cool Game',
        'url': 'https://creator.itch.io/cool-game',
        'cover_url': 'https://img.itch.zone/x.png',
        'min_price': 500,
        'classification': 'game',
        'user': {'username': 'Creator', 'display_name': 'Creator!'},
      }, isFavorited: true);
      expect(post?.id, 123);
      expect(post?.isFavorited, isTrue);
      expect(post?.uploaderName, 'creator');
      expect(post?.description, contains('Price: \$5.00'));
    });

    test('following parse excludes self', () {
      expect(
        itchFollowingFromHtml(
          '<a href="https://itch.io/profile/alice">a</a>'
          '<a href="https://itch.io/profile/okamiarata">me</a>'
          '<a href="https://itch.io/profile/bob">b</a>',
          self: 'okamiarata',
        ),
        ['alice', 'bob'],
      );
    });

    test('followed section is the personal feed', () {
      final FollowedSection section = followedSectionForHost('https://itch.io');
      expect(section.kind, FollowedSectionKind.listing);
      expect(section.tags, 'itch:feed');
      expect(sourceHasProfileSection('https://itch.io'), isTrue);
      expect(sourceHasFavouritesSection('https://itch.io'), isTrue);
    });
  });

  group('§478 itch post to Resources', () {
    test('kind suggestion + resource fields', () {
      final Post post = itchPostFromApiGame({
        'id': 5,
        'title': 'Paint Tool',
        'url': 'https://creator.itch.io/paint',
        'cover_url': 'https://img.itch.zone/y.png',
        'min_price': 0,
        'classification': 'tool',
        'user': {'username': 'creator'},
      })!;
      expect(itchResourceKind(post), ResourceKind.tool);
      final StudioResource resource = itchResourceFromPost(
        post,
        title: 'Paint Tool',
        url: 'https://creator.itch.io/paint',
        kind: ResourceKind.tool,
        category: 'Drawing',
      );
      expect(resource.category, 'Drawing');
      expect(resource.author, 'creator');
      expect(resource.imageUrl, 'https://img.itch.zone/y.png');
      expect(resource.tags, isNot(contains('itch_project')));
    });
  });

  group('§479 itch feeds user/tag/project', () {
    test('user resolver', () {
      expect(itchUserFeedUrl('creator'), 'https://itch.io/profile/creator.xml');
      expect(
        itchUserFeedUrl('https://creator.itch.io/'),
        'https://itch.io/profile/creator.xml',
      );
      expect(
        itchUserFeedUrl('https://itch.io/profile/creator'),
        'https://itch.io/profile/creator.xml',
      );
      expect(itchUserFeedUrl('https://example.com/x'), isNull);
    });

    test('tag resolver', () {
      expect(itchTagFeedUrl('furry'), 'https://itch.io/games/tag-furry.xml');
      expect(
        itchTagFeedUrl('comics/visual novel'),
        'https://itch.io/comics/tag-visual-novel.xml',
      );
      expect(
        itchTagFeedUrl('tag:puzzle'),
        'https://itch.io/games/tag-puzzle.xml',
      );
    });

    test('project resolver', () {
      expect(
        itchProjectFeedUrl('https://creator.itch.io/cool-game'),
        'https://creator.itch.io/cool-game/devlog.rss',
      );
      expect(
        itchProjectFeedUrl('creator/cool-game'),
        'https://creator.itch.io/cool-game/devlog.rss',
      );
      expect(
        itchProjectFeedUrl('https://creator.itch.io/cool-game/devlog/123/post'),
        'https://creator.itch.io/cool-game/devlog.rss',
      );
      expect(itchProjectFeedUrl('creator'), isNull);
    });

    test('recommended + resolver cards exist', () {
      expect(
        recommendedFeeds.any(
          (f) => f.url == 'https://itch.io/games/newest.xml',
        ),
        isTrue,
      );
      expect(
        feedResolverRecommendations
            .where((r) => r.name.startsWith('itch.io'))
            .length,
        4,
      );
    });
  });

  group('§480 itch.io Community forum', () {
    test('forum link normalization', () {
      expect(
        itchForumUrlFromInput('https://itch.io/community'),
        itchCommunityUrl,
      );
      expect(
        itchForumUrlFromInput('itch.io/board/10017/general-discussion'),
        'https://itch.io/board/10017/general-discussion',
      );
      expect(
        itchForumUrlFromInput('https://itch.io/t/123/hello?x=1'),
        'https://itch.io/t/123/hello',
      );
      expect(itchForumUrlFromInput('https://creator.itch.io/game'), isNull);
    });

    test('boards with category, description and last topic', () {
      final List<ItchForumBoard> boards = itchForumBoardsFromHtml(
        '<h1>itch.io Community</h1><h2>General</h2>'
        '<div><a href="/board/10017/general-discussion">'
        'General Discussion</a><p>Talk about things</p>'
        '<span>Last topic</span><a href="/t/999/hello">Hello there</a></div>'
        '<h2>itch.io</h2><div>'
        '<a href="https://itch.io/board/2/support">Questions &amp; Support</a>'
        '<p>Ask for help</p></div>',
      );
      expect(boards.length, 2);
      expect(boards.first.category, 'General');
      expect(boards.first.description, 'Talk about things');
      expect(boards.first.lastTopicUrl, 'https://itch.io/t/999/hello');
      expect(boards.last.category, 'itch.io');
    });

    test('topics, next cursor and topic posts', () {
      const String boardHtml =
          '<div><a href="/t/10/first">First topic</a>'
          '<span>by alice</span></div>'
          '<div><a href="/t/11/second">Second</a><span>by bob</span></div>'
          '<a href="/board/10017/general-discussion?before=10">Older</a>';
      expect(itchForumTopicsFromHtml(boardHtml).length, 2);
      expect(
        itchForumNextUrl(
          boardHtml,
          currentUrl: 'https://itch.io/board/10017/general-discussion',
        ),
        contains('before=10'),
      );
      final ItchForumTopic topic = itchForumTopicFromHtml(
        '<h1>Hello there</h1>'
        '<div class="community_post"><a href="/profile/alice">alice</a>'
        '<time>today</time><div class="post_body">First post body</div></div>'
        '<div class="community_post"><a href="/profile/bob">bob</a>'
        '<div class="post_body">Reply body</div></div>',
        url: 'https://itch.io/t/999/hello',
      );
      expect(topic.title, 'Hello there');
      expect(topic.posts.map((p) => p.author), ['alice', 'bob']);
      expect(topic.posts.last.body, 'Reply body');
    });
  });

  group('§505 itch collections cover/open/favorites', () {
    test('api game registers known post + url by real id', () {
      final Post post = itchPostFromApiGame({
        'id': 505001,
        'title': 'Artbook Game',
        'url': 'https://creator.itch.io/artbook-game',
        'cover_url': 'https://img.itch.zone/cover.png',
        'user': {'username': 'creator'},
      })!;
      expect(itchKnownPost(505001)?.id, post.id);
      expect(itchGameRefUrl(505001), 'https://creator.itch.io/artbook-game');
      registerItchGameUrl(505002, 'https://other.itch.io/x');
      expect(itchGameRefUrl(505002), 'https://other.itch.io/x');
    });

    test('pool token opens collection, favorites supported', () {
      expect(itchSearchQuery('pool:77 order:pool').collectionId, 77);
      expect(sourceHasFavouritesSection('https://itch.io'), isTrue);
    });

    test('gallery song adopts the playback bar', () {
      final Post song = Post(
        id: 505003,
        file: 'https://cdn.example/song.mp3',
        sample: 'https://img.example/cover.png',
        preview: 'https://img.example/cover.png',
        width: 400,
        height: 400,
        ext: 'mp3',
        size: 0,
        variants: null,
        tags: const {
          'artist': ['some_artist'],
          'general': ['music'],
        },
        uploaderId: 0,
        uploaderName: 'some_artist',
        createdAt: DateTime(2026, 12, 15),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: Rating.s,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: 'My Song',
        sources: const [],
        pools: null,
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: false,
          children: [],
        ),
      );
      registerGalleryMediaPlayback(
        song,
        playerKey: 'https://cdn.example/song.mp3',
        host: 'furaffinity.net',
      );
      expect(PlaylistPlayback.instance.item?.sourcePostId, 505003);
      expect(
        PlaylistPlayback.instance.playerKey,
        'https://cdn.example/song.mp3',
      );
      expect(PlaylistPlayback.instance.item?.isVideo, isFalse);
      PlaylistPlayback.instance.clear();
    });
  });

  group('§481 itch.io devlogs in Feeds', () {
    test('global + classification devlog feeds', () {
      expect(itchDevlogsFeedUrl(''), 'https://itch.io/devlogs.xml');
      expect(itchDevlogsFeedUrl('all'), 'https://itch.io/devlogs.xml');
      expect(
        itchDevlogsFeedUrl('games'),
        'https://itch.io/devlogs/most-recent/games.xml',
      );
      expect(
        recommendedFeeds.any((f) => f.url == 'https://itch.io/devlogs.xml'),
        isTrue,
      );
    });
  });
}
