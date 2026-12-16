import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§463 capabilities omit nonexistent Follow/Favourites', () {
    final e621 = multimediaGallerySourceCapabilities('https://e621.net');
    expect(e621.follows, isFalse);
    expect(e621.favourites, isTrue);

    final rule34 = multimediaGallerySourceCapabilities('https://rule34.xxx');
    expect(rule34.follows, isFalse);
    expect(rule34.favourites, isFalse);

    final furAffinity = multimediaGallerySourceCapabilities(
      'https://www.furaffinity.net',
    );
    expect(furAffinity.follows, isTrue);
    expect(furAffinity.favourites, isTrue);
  });

  test('§463 activated Gallery list hides while switches open', () {
    // No duplicate avatar, no displacement on activate.
    expect(
      multimediaShowActivatedGallery(adding: true, galleryExpanded: true),
      isFalse,
    );
    expect(
      multimediaShowActivatedGallery(adding: true, galleryExpanded: false),
      isTrue,
    );
    expect(
      multimediaShowActivatedGallery(adding: false, galleryExpanded: true),
      isTrue,
    );
    expect(
      multimediaShowActivatedGallery(adding: false, galleryExpanded: false),
      isTrue,
    );
  });

  Future<void> pumpBar(WidgetTester tester, String host) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MultimediaGalleryModeBar(
            identity: Identity(
              id: 463,
              host: host,
              username: 'okamiarata',
              headers: null,
            ),
            mode: MultimediaGalleryMode.newPosts,
            onModeChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('§463 e621: no Follows button, no banner', (tester) async {
    await pumpBar(tester, 'https://e621.net');
    expect(find.text('Follows'), findsNothing);
    expect(find.textContaining('has no artist follows'), findsNothing);
    expect(find.text('Subscriptions'), findsOneWidget);
    expect(find.text('Favourites'), findsOneWidget);
  });

  testWidgets('§463 Rule34: Bookmarks alone, no Favourites', (tester) async {
    await pumpBar(tester, 'https://rule34.xxx');
    expect(find.text('Follows'), findsNothing);
    expect(find.text('Favourites'), findsNothing);
    expect(find.text('Bookmarks'), findsOneWidget);
  });

  testWidgets('§463 FurAffinity keeps Follows and Favourites', (tester) async {
    await pumpBar(tester, 'https://www.furaffinity.net');
    expect(find.text('Follows'), findsOneWidget);
    expect(find.text('Favourites'), findsOneWidget);
  });
}
