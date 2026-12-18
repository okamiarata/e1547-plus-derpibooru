import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §670: FurAffinity submissions in Feeds open on tap (Okami
/// 2026-12-17, honovy/rumok Article cards). The card seeds a
/// partial and pushes the Gallery loading detail at once
/// through the exact FA account; every feed card shows opening
/// feedback and ignores repeat taps while resolving. The
/// Feeds source selector keeps opening (verified, not changed).
void main() {
  late TestEnvironment env;
  late AppStorage storage;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
  });

  tearDownAll(() => env.dispose());

  Widget wrap(Widget page) =>
      env.app(page, providers: [Provider<AppStorage>.value(value: storage)]);

  test('§670 FA feed partial seeds author, thumb and partial marker', () {
    const FeedItem item = FeedItem(
      title: 'Adopt open',
      link: 'https://www.furaffinity.net/view/12345678/',
      summary: 'by rumok',
      imageUrl: 'https://t.furaffinity.net/12345678@600-1738609746.jpg',
      feedTitle: 'FurAffinity',
      feedUrl: 'furaffinity://feed?content=both',
    );
    final PartialPost partial = furAffinityFeedPartialPost(item, 12345678);
    expect(partial.id, 12345678);
    expect(partial.uploaderName, 'rumok');
    expect(partial.preview, item.imageUrl);
    expect(partial.sample, item.imageUrl);
    expect(partial.file, isNull);
    expect(partial.size, 0);
    expect(partial.createdAt.millisecondsSinceEpoch, 0);
    expect(partial.rating, Rating.s);
    // Canonical link is /view/<id>/, never /posts/<id>.
    expect(furAffinitySubmissionUrl(12345678), item.link);
    expect(furAffinitySubmissionIdFromLink(item.link), 12345678);
  });

  test('§670 video banner never shows while shared player plays', () {
    // e621 #6936210: bar 00:04/00:44 playing, banner stuck.
    expect(
      videoFailedBannerVisible(
        failed: true,
        playing: true,
        position: const Duration(seconds: 4),
        duration: const Duration(seconds: 44),
        rendered: false,
      ),
      isFalse,
    );
    expect(
      videoFailedBannerVisible(
        failed: true,
        playing: false,
        position: const Duration(seconds: 4),
        duration: const Duration(seconds: 44),
        rendered: false,
      ),
      isFalse,
    );
    expect(
      videoFailedBannerVisible(
        failed: true,
        playing: false,
        position: Duration.zero,
        duration: Duration.zero,
        rendered: true,
      ),
      isFalse,
    );
    // Real failure still shows with retry.
    expect(
      videoFailedBannerVisible(
        failed: true,
        playing: false,
        position: Duration.zero,
        duration: Duration.zero,
        rendered: false,
      ),
      isTrue,
    );
  });

  displayTest('§670 card shows opening feedback, repeat tap ignored', (
    tester,
  ) async {
    final Completer<PublicationLinkResolution> gate =
        Completer<PublicationLinkResolution>();
    int resolves = 0;
    const FeedItem item = FeedItem(
      title: 'Adopt open',
      link: 'https://derpibooru.org/images/3949871',
      summary: 'by rumok',
      feedTitle: 'Derpibooru',
      feedUrl: 'https://derpibooru.org',
    );
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: FeedItemCard(
            item: item,
            resolveLink:
                (
                  String link, {
                  String? furAffinityCookie,
                  String? tailspaceCookie,
                }) {
                  resolves++;
                  return gate.future;
                },
          ),
        ),
      ),
    );
    await env.settle(tester);

    await tester.tap(find.text('Adopt open'));
    await tester.pump();
    expect(find.byKey(const Key('feed-card-opening')), findsOneWidget);
    expect(resolves, 1);

    await tester.tap(find.text('Adopt open'), warnIfMissed: false);
    await tester.pump();
    expect(resolves, 1);

    gate.complete(
      const PublicationLinkFailed('That post could not be loaded.'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('feed-card-opening')), findsNothing);
  });

  displayTest('§670 Feeds source selector still opens', (tester) async {
    final FeedRepository repository = FeedRepository(database: env.sqlite);
    for (final FeedSubscription feed in await repository.all()) {
      await repository.delete(feed.id!);
    }
    await repository.insert(furAffinityFeedSubscription());
    await tester.pumpWidget(wrap(const FeedsPage()));
    await tester.pumpAndSettle();

    // RSS icon + chevron in the app bar opens the sheet.
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down).first);
    await tester.pumpAndSettle();
    expect(find.text('All feeds'), findsOneWidget);
    expect(find.text('FurAffinity'), findsWidgets);

    // Tapping outside closes it.
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('All feeds'), findsNothing);
  });
}
