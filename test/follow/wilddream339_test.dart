import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter_test/flutter_test.dart';

const String _watchlistHtml = '''
<html><head><title>tester - WildDream Art</title></head><body>
<h4>His watches<small>（2）</small></h4>
<ul class="list-group">
<a href="/user/attack_ret" title="Display One" class="list-group-item">
<img src="/Public/uploads/avatar/8597/avatar_small.webp"> Display One </a>
<a href="/user/bobz" title="Display Two" class="list-group-item">
<img src="/Public/uploads/avatar/3523/avatar_small.webp"> Display Two </a>
</ul>
<ul class="pagination">
<li class="active"><a href="/art/userpage/watchlist?userpagename=tester&amp;page=1">1</a></li>
<li><a href="/art/userpage/watchlist?userpagename=tester&amp;page=2">2</a></li>
</ul>
</body></html>
''';

const String _activityHtml = '''
<html><head><title>WildDream Art</title></head><body>
<div class="panel panel-default">
<div class="panel-heading">
<div class="pull-left"><a href="/user/attack_ret"><img src="/Public/uploads/avatar/8597/avatar_small.webp"> Display One</a></div>
<div class="pull-right"><small>Posted on 2周前</small></div>
</div>
<div class="panel-body"><a href="/Art/view/47346">
<img src="/Public/uploads/artwork/8597/preview/47346.webp" alt="Jeans by Display One">
</a></div>
<div class="panel-footer">
<a href="/Art/view/47346">Jeans</a><br>Some description<br>
<a href="Javascript: void(0)" onclick="fav(1, 47346);">Favorite（<span>2</span>）</a>
| <a href="Javascript: void(0)">Comment</a>
<form><a href="/user/tester"><img src="/Public/uploads/avatar/7053/avatar_small.webp"></a></form>
</div></div>
<ul class="pager">
<a href="/art/index/activity/page/1">Previous page</a>
<a href="/art/index/activity/page/3">Next page</a>
</ul>
</body></html>
''';

void main() {
  group('§339 WildDream HAR 2026-12-14', () {
    test('watchlist parses id, username, display name, pagination', () {
      final parsed = wildDreamWatchlistPageFromHtml(_watchlistHtml);
      expect(parsed.follows.length, 2);
      expect(parsed.follows.first.id, 8597);
      expect(parsed.follows.first.username, 'attack_ret');
      expect(parsed.follows.first.displayName, 'Display One');
      expect(parsed.follows.first.avatarUrl, contains('/avatar/8597/'));
      expect(parsed.hasNextPage, isTrue);
      final last = wildDreamWatchlistPageFromHtml(_watchlistHtml, page: 2);
      expect(last.hasNextPage, isFalse);
    });

    test('activity query and followed section listing', () {
      expect(
        wildDreamSearchQuery('wilddream:activity').kind,
        WildDreamQueryKind.activity,
      );
      final FollowedSection section = followedSectionForHost(
        'https://www.wilddream.net',
      );
      expect(section.kind, FollowedSectionKind.listing);
      expect(section.tags, 'wilddream:activity');
    });

    test('activity card author is heading artist, not own avatar', () {
      final parsed = wildDreamActivityPageFromHtml(_activityHtml, page: 2);
      expect(parsed.posts.length, 1);
      final Post post = parsed.posts.single;
      expect(post.id, 47346);
      expect(post.uploaderId, 8597);
      expect(post.uploaderName, 'attack_ret');
      expect(post.description, contains('Jeans'));
      expect(post.description, contains('Some description'));
      expect(post.favCount, 2);
      expect(post.createdAt.millisecondsSinceEpoch, greaterThan(0));
      expect(parsed.hasNextPage, isTrue);
    });

    UserClient clientWith(
      void Function(RequestOptions, RequestInterceptorHandler) onRequest,
    ) {
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://www.wilddream.net'));
      dio.interceptors.add(InterceptorsWrapper(onRequest: onRequest));
      return UserClient(
        dio: dio,
        identity: const Identity(
          id: 1,
          host: 'https://www.wilddream.net',
          username: 'tester',
          headers: {'Cookie': 'session=TEST'},
        ),
      );
    }

    test('follows paginates watchlist query pages', () async {
      final List<String> seen = [];
      final UserClient client = clientWith((options, handler) {
        seen.add('${options.uri.path}?${options.uri.query}');
        handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: options.uri.queryParameters['page'] == '1'
                ? _watchlistHtml
                : _watchlistHtml.replaceAll('page=2', 'page=1'),
          ),
        );
      });
      final List<WildDreamFollow> follows = await client.wildDreamFollows();
      expect(follows.map((f) => f.username), ['attack_ret', 'bobz']);
      expect(seen.first, contains('/art/userpage/watchlist'));
      expect(seen.first, contains('userpagename=tester'));
      expect(seen.length, 2);
    });

    test('unwatch GETs deletewatch/userid and confirms 1', () async {
      final List<String> seen = [];
      final UserClient client = clientWith((options, handler) {
        seen.add('${options.method} ${options.uri.path}');
        handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: options.uri.path.contains('watchlist') ? _watchlistHtml : '1',
          ),
        );
      });
      expect(client.supportsArtistFollow, isTrue);
      await client.setArtistFollow(
        const User(
          id: 8597,
          name: 'attack_ret',
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: false,
      );
      expect(seen.last, 'GET /art/userpage/deletewatch/userid/8597');
    });

    test('watch GETs addwatch/userid for unwatched artist', () async {
      final List<String> seen = [];
      final UserClient client = clientWith((options, handler) {
        seen.add('${options.method} ${options.uri.path}');
        handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: options.uri.path.contains('watchlist') ? _watchlistHtml : '1',
          ),
        );
      });
      await client.setArtistFollow(
        const User(
          id: 4242,
          name: 'newartist',
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: true,
      );
      expect(seen.last, 'GET /art/userpage/addwatch/userid/4242');
    });
  });
}
