import 'package:e1547/pool/pool.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Pools on sources without pools must say so honestly instead of
/// "Failed to load pools" (the DeviantArt screenshot), and Bluesky
/// Pools lists custom feeds with the guest limit stated.
void main() {
  setUpAll(initializeTestApp);

  late TestEnvironment env;

  Future<void> openPools(WidgetTester tester) async {
    await tester.runAsync(() => tester.pumpWidget(env.app(const PoolsPage())));
    await env.settle(tester, animating: true);
  }

  group('DeviantArt', () {
    setUp(
      () async =>
          env = await TestEnvironment.start(host: 'https://deviantart.com'),
    );
    tearDown(() => env.dispose());

    displayTest('Pools explains instead of failing', (tester) async {
      await openPools(tester);
      // Guest: the collections page states the OAuth sign-in
      // requirement instead of running a pool query.
      expect(find.byType(DeviantArtCollectionsPage), findsOneWidget);
      expect(find.textContaining('DeviantArt has no pools'), findsOneWidget);
      expect(find.textContaining('OAuth'), findsOneWidget);
      expect(find.textContaining('Failed to load pools'), findsNothing);
    });
  });

  group('Yerf', () {
    setUp(
      () async =>
          env = await TestEnvironment.start(host: 'https://yerf.metafur.org'),
    );
    tearDown(() => env.dispose());

    displayTest('Pools lists artist pools instead of failing', (tester) async {
      await openPools(tester);
      // Each artist's posts are a synthetic pool (2026-12-09).
      expect(find.byType(YerfPoolsPage), findsOneWidget);
      // The artist index fetch is in flight against the test
      // host; let its connect timeout fire so no timer is
      // left pending at teardown.
      await tester.pump(const Duration(seconds: 13));
      expect(find.textContaining('Yerf has no pools'), findsNothing);
      expect(find.textContaining('Failed to load pools'), findsNothing);
    });
  });

  group('FurAffinity', () {
    setUp(
      () async =>
          env = await TestEnvironment.start(host: 'https://furaffinity.net'),
    );
    tearDown(() => env.dispose());

    displayTest('Pools explains instead of failing', (tester) async {
      await openPools(tester);
      // Synthetic parent/children pools from favorites replace
      // the old has-no-pools dead end.
      expect(find.byType(FurAffinityPoolsPage), findsOneWidget);
      expect(find.textContaining('Failed to load pools'), findsNothing);
    });
  });

  group('Bluesky guest', () {
    setUp(
      () async => env = await TestEnvironment.start(host: 'https://bsky.app'),
    );
    tearDown(() => env.dispose());

    displayTest('Pools lists feeds and states the guest limit', (tester) async {
      await openPools(tester);
      expect(find.byType(BlueskyFeedsPage), findsOneWidget);
      expect(find.textContaining('Saved feeds need'), findsOneWidget);
      expect(find.textContaining('Failed to load pools'), findsNothing);
    });
  });
}
