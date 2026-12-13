import 'package:e1547/post/post.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/environment.dart';
import '../../_support/fixtures.dart';
import '../../_support/harness.dart';

void main() {
  setUpAll(initializeTestApp);

  late TestEnvironment env;
  late List<int> posts;

  setUp(() async {
    env = await TestEnvironment.start();
    env.fake.state.users.add({'id': 1014, 'name': 'uploader'});
    posts = env.fake.state.posts.map((e) => e['id']! as int).toList();
    env.fake.state.posts.first['uploader_id'] = 1014;
    env.fake.state.favoritesOf['uploader'] = {posts[1], posts[2]};
  });

  tearDown(() => env.dispose());

  User uploader() => E621User.fromJson({
    ...loadFixtureList('user.json').first,
    'id': 1014,
    'name': 'uploader',
    'post_upload_count': 1,
    'favorite_count': 2,
    'pool_version_count': 0,
    'wiki_page_version_count': 31,
    'upload_karma': 12,
    'upload_slots': 7,
    'positive_feedback_count': 3,
    'negative_feedback_count': 1,
    'can_approve_posts': true,
    'is_verified': false,
  });

  Future<void> show(WidgetTester tester) async {
    await tester.runAsync(
      () => tester.pumpWidget(env.app(UserPage(user: uploader()))),
    );
    await env.settle(tester);
  }

  List<int> row(WidgetTester tester, String title) => tester
      .widgetList<PostRowTile>(
        find.descendant(
          of: find.ancestor(
            of: find.text(title),
            matching: find.byType(PostRowSection),
          ),
          matching: find.byType(PostRowTile, skipOffstage: false),
        ),
      )
      .map((e) => e.post.id)
      .toList();

  test(
    'a profile searches uploads with uploader: off Danbooru, user: on it',
    () {
      final User user = uploader();
      // Philomena answers nothing to `user:` — Derpibooru, Furbooru,
      // Ponybooru and Tantabus all search uploads with `uploader:`.
      expect(
        userUploadsParams(host: 'derpibooru.org', user: user).tags,
        'uploader:uploader',
      );
      expect(
        userUploadsParams(host: 'https://derpibooru.org', user: user).tags,
        'uploader:uploader',
      );
      expect(
        userUploadsParams(host: 'tantabus.ai', user: user).tags,
        'uploader:uploader',
      );
      expect(
        userUploadsParams(host: 'furbooru.org', user: user).tags,
        'uploader:uploader',
      );
      expect(
        userUploadsParams(host: 'ponybooru.org', user: user).tags,
        'uploader:uploader',
      );
      expect(
        userUploadsParams(host: 'www.derpibooru.org', user: user).tags,
        'uploader:uploader',
      );
      expect(
        userUploadsParams(host: 'furaffinity.net', user: user).tags,
        'uploader:uploader',
      );
      // Danbooru-family hosts keep `user:` — e621 answers nothing to
      // `uploader:` there.
      expect(
        userUploadsParams(host: 'e621.net', user: user).tags,
        'user:uploader',
      );
      expect(
        userUploadsParams(host: 'e926.net', user: user).tags,
        'user:uploader',
      );
      expect(
        userUploadsParams(host: 'blep.art', user: user).tags,
        'user:uploader',
      );
    },
  );

  displayTest('a profile lists the uploads and the favorites of its user', (
    tester,
  ) async {
    await show(tester);

    expect(row(tester, 'Uploads'), [posts[0]]);
    expect(row(tester, 'Favorites'), unorderedEquals([posts[1], posts[2]]));
  });

  displayTest(
    'a profile on a non-Danbooru host lists uploads through uploader:',
    (tester) async {
      // The test host is not a Danbooru host, so the profile searches
      // `uploader:<name>` (the Philomena shape) — the row must still
      // list exactly this user's uploads, not every post.
      await show(tester);

      expect(row(tester, 'Uploads'), [posts[0]]);
      // The fake answers `user:` too, so the row alone cannot
      // catch a revert to `user:` — assert the query sent.
      expect(
        env.fake.requests.any(
          (request) =>
              request.path == '/posts.json' &&
              request.query['tags'] == 'uploader:uploader',
        ),
        isTrue,
      );
      expect(
        env.fake.requests.any(
          (request) => request.query['tags'] == 'user:uploader',
        ),
        isFalse,
      );
    },
  );

  displayTest('a profile row updates with changes to its posts', (
    tester,
  ) async {
    await show(tester);
    final Post upload = env.client.posts.postCache.get(posts[0])!;

    env.client.posts.postCache.set(upload.copyWith(isDeleted: true));
    await env.settle(tester);

    final PostRowTile tile = tester.widget(
      find.byWidgetPredicate((e) => e is PostRowTile && e.post.id == posts[0]),
    );
    expect(tile.post.isDeleted, isTrue);
  });

  displayTest('a profile shows Subscribe and Save buttons', (tester) async {
    await show(tester);
    expect(find.text('Subscribe'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Send to Contacts'), findsOneWidget);
  });

  displayTest(
    'a profile always shows Subscribe and Block buttons with real size',
    (tester) async {
      // FurAffinity profile (Okami 2026-12-12): no subscription
      // or block button was visible. Both must render with a
      // non-zero size on the profile itself, not only in the
      // overflow menu.
      await show(tester);
      expect(find.text('Subscribe'), findsOneWidget);
      expect(find.text('Block'), findsOneWidget);
      for (final String label in ['Subscribe', 'Block']) {
        final size = tester.getSize(find.text(label));
        expect(size.height, greaterThan(0), reason: label);
        expect(size.width, greaterThan(0), reason: label);
      }
    },
  );

  displayTest('a profile shows when its user keeps favorites private', (
    tester,
  ) async {
    env.fake.state.privateFavorites.add('uploader');

    await show(tester);

    expect(row(tester, 'Uploads'), [posts[0]]);
    expect(find.text('uploader keeps their favorites private'), findsOneWidget);
  });

  displayTest(
    'a profile lists the fields of its user and leaves out empty counts',
    (tester) async {
      await show(tester);

      Finder tile(String title) => find.ancestor(
        of: find.text(title, skipOffstage: false),
        matching: find.byType(UserInfoTile, skipOffstage: false),
      );
      Finder shown(String title, String value) => find.descendant(
        of: tile(title),
        matching: find.text(value, skipOffstage: false),
      );

      expect(shown('wiki edits', '31'), findsOneWidget);
      expect(tile('pool edits'), findsNothing);
      expect(shown('upload karma', '12'), findsOneWidget);
      expect(shown('upload slots', '7'), findsOneWidget);
      expect(
        shown('feedback', '3 positive, 0 neutral, 1 negative'),
        findsOneWidget,
      );
      expect(shown('permissions', 'approve posts'), findsOneWidget);
      expect(shown('status', 'unactivated'), findsOneWidget);
    },
  );
}
