import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  late Settings settings;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await Settings.getInstance();
  });

  testWidgets('F-List pools grid shows character pools (Nick)', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FListPoolsPage(
            loader: (token) async => const [
              FListCharacterPool(name: 'Nick', bookmarked: true),
              FListCharacterPool(name: 'Stolas'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nick'), findsOneWidget);
    expect(find.text('Bookmarked character pool'), findsOneWidget);
    expect(find.text('Stolas'), findsOneWidget);
    expect(find.textContaining('has no pools'), findsNothing);
  });

  testWidgets('Nick pool page lists only Nick linked images', (tester) async {
    const FListCharacterPool nick = FListCharacterPool(
      name: 'Nick',
      characterId: '123',
      bookmarked: true,
    );
    // Cover and first image are the profile image, then
    // Nick's linked images.
    final List<Post> posts = fListCharacterPoolPostsWithProfile(
      fListGalleryPostsFromImages({
        'images': [
          {'image_id': '1', 'extension': 'jpg', 'name': 'Nick'},
          {'image_id': '2', 'extension': 'png', 'name': 'Nick'},
        ],
        'error': '',
      }),
      nick,
    );
    expect(posts.first.file, nick.avatar);
    expect(posts.first.preview, nick.cover);
    await tester.pumpWidget(
      MaterialApp(
        home: Provider<Settings>.value(
          value: settings,
          child: FListCharacterPoolPage(
            pool: nick,
            loader: (pool, token) async =>
                (pool: pool.copyWith(count: posts.length), posts: posts),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nick'), findsWidgets);
    expect(find.text('3 images · Open character'), findsOneWidget);
  });
}
