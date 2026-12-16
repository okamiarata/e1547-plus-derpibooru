import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§433 creator JSON carries user profile image', () {
    final FanboxCreator? creator = fanboxCreatorFromJson({
      'creatorId': 'kaboozy',
      'user': {
        'userId': '42',
        'name': 'Kaboozy',
        'iconUrl': 'https://example.com/avatar.png',
      },
    });
    expect(creator?.iconUrl, 'https://example.com/avatar.png');
    expect(creator?.copyWith(name: 'K').iconUrl, creator?.iconUrl);
  });

  testWidgets('§433 subscribed creator tile shows profile image', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FanboxHomeBody(
            loadSubscribedCreators: () async => const [
              FanboxCreator(
                creatorId: 'kaboozy',
                userId: '42',
                name: 'Kaboozy',
                iconUrl: 'https://example.com/avatar.png',
                isFollowed: true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Subscribed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Kaboozy').hitTestable(), findsOneWidget);
    expect(find.byType(Image).hitTestable(), findsWidgets);
    await tester.pump(const Duration(seconds: 60));
  });

  testWidgets('§433 feed source icon is FANBOX subscription avatar', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FeedSourceIcon(feedUrl: fanboxCreatorFeedUrl('kaboozy')),
        ),
      ),
    );
    expect(find.byType(FanboxSubscriptionIcon), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
