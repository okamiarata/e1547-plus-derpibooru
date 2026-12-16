import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';
import '../_support/images.dart';
import '../_support/video.dart';

/// §558 (Okami): tapping the playback-bar name opened
/// nothing — not for the Lethargy song, not for a video,
/// not from Multimedia Home. The bar navigated from the
/// Navigator's own context, but Client and friends live
/// in the MaterialApp builder, below the Navigator, so
/// reading them from that context threw silently. This
/// harness mirrors lib/app/widget/app.dart: providers
/// inside the builder around the Navigator child and the
/// bar, and no ImageCacheSize/PostFilter provider at
/// shell level.
void main() {
  late TestEnvironment env;
  late IdentityClient identities;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    identities = IdentityClient(database: env.sqlite);
    final Identity tester = await identities.add(
      IdentityRequest(host: env.fake.url, username: 'tester'),
    );
    await identities.activate(tester.id);
  });

  tearDownAll(() async {
    identities.dispose();
    await env.dispose();
  });

  tearDown(PlaylistPlayback.instance.clear);

  Future<void> pumpShell(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    drawerCollapsedSwitch.value = true;
    drawerExpandedSwitch.value = false;
    addTearDown(() {
      drawerExpandedSwitch.value = false;
      drawerCollapsedSwitch.value = false;
    });
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        builder: (context, child) => MultiProvider(
          providers: [
            Provider<Client>.value(value: env.client),
            Provider<Client?>.value(value: env.client),
            Provider<AppStorage>.value(value: env.client.storage),
            Provider<Settings>.value(value: env.settings),
            ChangeNotifierProvider<IdentityClient>.value(value: identities),
            ChangeNotifierProvider<TraitsClient>.value(
              value: TraitsClient(database: env.sqlite),
            ),
            ChangeNotifierProvider<VideoService>.value(
              value: fakeVideoService(),
            ),
            Provider<BaseCacheManager>.value(
              value: const NoImageCacheManager(),
            ),
            NavigationProvider(
              destinations: [
                NamedRouterDrawerDestination(
                  name: 'Home',
                  icon: const Icon(Icons.home),
                  path: '/',
                  builder: (_) => const Scaffold(body: Text('home page')),
                ),
              ],
              drawerHeader: (context) => const CurrentIdentityTile(),
              drawerRailAvatar: (context) => const UserRailAvatar(),
            ),
          ],
          child: RouterDrawerMenuLayout(
            navigatorKey: navigatorKey,
            child: Stack(
              children: [
                child!,
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: PlaylistPlaybackBar(),
                ),
              ],
            ),
          ),
        ),
        home: const Scaffold(body: Center(child: Text('content'))),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  for (final (String label, PlaylistItem item) in [
    (
      'song',
      const PlaylistItem(
        id: 5581,
        title: 'Lethargy',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.link,
        artist: 'An Artist',
        url: 'https://example.net/lethargy.mp3',
      ),
    ),
    (
      'video',
      const PlaylistItem(
        id: 5582,
        title: 'A Video',
        mediaKind: PlaylistMediaKind.video,
        sourceKind: PlaylistSourceKind.link,
        artist: 'An Artist',
        url: 'https://example.net/video.mp4',
      ),
    ),
  ]) {
    testWidgets('§558 bar name opens the playing $label', (tester) async {
      PlaylistPlayback.instance.start(item, item.playableUrl);
      await pumpShell(tester);
      expect(find.text(item.title), findsOneWidget);
      await tester.tap(find.text(item.title));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(PostDetail), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Playback was not restarted or cleared by opening.
      expect(PlaylistPlayback.instance.item?.title, item.title);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 26));
    });
  }
}
