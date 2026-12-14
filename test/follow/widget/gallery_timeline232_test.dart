import 'package:e1547/app/app.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';
import '../../_support/posts.dart';

/// §232 (Okami 2026-12-13): no separate Subscribed Timeline
/// — the Gallery timelines already show subscriptions.
/// §314 supersedes the §232/§280 Posts/Pools split inside
/// Gallery Timeline: Timeline is normal posts only and the
/// separate Gallery Comics Timeline holds Pools/Parents.
void main() {
  setUpAll(initializeTestApp);

  test('there is no Subscribed Timeline destination', () {
    expect(
      rootDestintations.map((d) => d.path),
      isNot(contains('/gallery/subscribed-timeline')),
    );
    expect(
      rootDestintations.whereType<NamedRouterDrawerDestination>().map(
        (d) => d.name,
      ),
      isNot(contains('Subscribed Timeline')),
    );
  });

  test('galleryTimelinePosts keeps normal posts only (§314)', () {
    expect(
      galleryTimelinePosts([
        samplePost(),
        samplePost(id: 2, pools: [7]),
        samplePost(
          id: 4,
          tags: const {
            'general': ['comic:demo'],
          },
        ),
      ]).map((p) => p.id),
      [1],
    );
  });
}
