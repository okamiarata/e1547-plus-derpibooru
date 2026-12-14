import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const FeedItem item = FeedItem(
    title: 'Post',
    link: 'https://www.fanbox.cc/@keityo/posts/123',
    summary: 'Creator Name\nSupporters-only post on FANBOX',
    feedTitle: 'pixivFANBOX @keityo',
    feedUrl: 'fanbox://creator/keityo',
    authorName: 'Creator Name',
    authorAvatarUrl: 'https://example.com/avatar.png',
    authorUrl: 'https://www.fanbox.cc/@keityo',
  );

  test('§313 parser keeps creator name/avatar and resolves id', () {
    final List<FeedItem> items = fanboxFeedItemsFromJson({
      'body': {
        'posts': [
          {
            'id': '123',
            'creatorId': 'keityo',
            'title': 'Post',
            'feeRequired': 100,
            'isRestricted': true,
            'user': {
              'name': 'Creator Name',
              'iconUrl': 'https://example.com/avatar.png',
            },
          },
        ],
      },
    }, creatorId: '');
    expect(items.single.authorName, 'Creator Name');
    expect(items.single.authorAvatarUrl, 'https://example.com/avatar.png');
    expect(items.single.authorUrl, 'https://www.fanbox.cc/@keityo');
    expect(fanboxCreatorIdFromItem(items.single), 'keityo');
    // Paywall copy is preserved; creator data does not unlock it.
    expect(items.single.summary, contains('Supporters-only'));
    // Old items without author fields still resolve from link.
    expect(
      fanboxCreatorIdFromItem(
        const FeedItem(
          title: 'Old',
          link: 'https://www.fanbox.cc/@keityo/posts/9',
          feedTitle: 'pixivFANBOX @keityo',
          feedUrl: 'fanbox://home',
        ),
      ),
      'keityo',
    );
  });

  testWidgets('§313 creator row: avatar, big name, handle, tap', (
    tester,
  ) async {
    bool tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FanboxCreatorRow(item: item, onTap: () => tapped = true),
        ),
      ),
    );
    expect(find.text('Creator Name'), findsOneWidget);
    expect(find.text('pixivFANBOX @keityo'), findsOneWidget);
    final CircleAvatar avatar = tester.widget(find.byType(CircleAvatar));
    expect(avatar.radius, 20);
    expect(avatar.backgroundImage, isA<NetworkImage>());
    final Text name = tester.widget(find.text('Creator Name'));
    expect(name.style?.fontSize, greaterThanOrEqualTo(16));
    await tester.tap(find.text('Creator Name'));
    expect(tapped, isTrue);
  });

  testWidgets('§313 creator row fallback is initial avatar', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FanboxCreatorRow(
            item: FeedItem(
              title: 'Post',
              link: 'https://www.fanbox.cc/@keityo/posts/123',
              feedTitle: 'pixivFANBOX @keityo',
              feedUrl: 'fanbox://creator/keityo',
            ),
          ),
        ),
      ),
    );
    expect(find.text('@keityo'), findsOneWidget);
    expect(find.text('k'), findsOneWidget);
  });
}
