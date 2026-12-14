import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§326 Creator drawer order by divider sections, no names', () {
    final List<String?> paths = [
      for (final destination in rootDestintations) destination.path,
    ];
    int at(String path) => paths.indexOf(path);

    // Exact Creator order (shared Home/Search/Timeline first).
    const List<String> creatorOrder = [
      '/',
      '/search',
      '/timeline',
      '/projects',
      '/requests',
      '/custom-templates',
      '/unfinished',
      '/finished',
      '/upload',
      '/references',
      '/calculator',
      '/all-works',
      '/artworks',
      '/commissions',
      '/comics',
      '/fan-arts',
      '/ych',
      '/art-trades',
      '/photography',
      '/crafting',
      '/music-video',
      '/writing',
      '/mixed-media-others',
      '/commission-platforms',
      '/materials',
      '/services',
      '/shop-lists',
    ];
    for (int i = 0; i + 1 < creatorOrder.length; i++) {
      expect(
        at(creatorOrder[i]),
        lessThan(at(creatorOrder[i + 1])),
        reason: '${creatorOrder[i]} before ${creatorOrder[i + 1]}',
      );
    }
    // Shared bottom block stays below the Creator blocks.
    expect(at('/shop-lists'), lessThan(at('/history')));
    expect(at('/shop-lists'), lessThan(at('/settings')));
    expect(at('/settings'), lessThan(at('/how-to-use')));

    // Divider groups per block; Home/Search/Timeline resolve
    // to creator-top in Creator mode (groupBuilder) while
    // keeping their Gallery groups statically (§325).
    NamedRouterDrawerDestination destinationOf(String path) =>
        rootDestintations.firstWhere((destination) => destination.path == path)
            as NamedRouterDrawerDestination;
    for (final String path in ['/', '/search', '/timeline']) {
      expect(destinationOf(path).groupBuilder, isNotNull, reason: path);
    }
    expect(destinationOf('/').group, 'gallery-discovery');
    expect(destinationOf('/search').group, 'gallery-discovery');
    expect(destinationOf('/timeline').group, 'gallery-local');
    for (final String path in [
      '/projects',
      '/requests',
      '/custom-templates',
      '/unfinished',
      '/finished',
      '/upload',
    ]) {
      expect(destinationOf(path).group, 'creator-workflow', reason: path);
    }
    for (final String path in ['/references', '/calculator']) {
      expect(destinationOf(path).group, 'creator-tools', reason: path);
    }
    for (final String path in [
      '/all-works',
      '/artworks',
      '/commissions',
      '/comics',
      '/fan-arts',
      '/ych',
      '/art-trades',
      '/photography',
      '/crafting',
      '/music-video',
      '/writing',
      '/mixed-media-others',
    ]) {
      expect(destinationOf(path).group, 'creator-works', reason: path);
    }
    for (final String path in [
      '/commission-platforms',
      '/materials',
      '/services',
      '/shop-lists',
    ]) {
      expect(destinationOf(path).group, 'creator-shop', reason: path);
    }

    // Existing equivalent names kept, entries separate.
    final List<String> names = [
      for (final destination in rootDestintations)
        if (destination is NamedRouterDrawerDestination) destination.name,
    ];
    expect(names, contains('Custom Templates'));
    expect(names, contains('Fan Arts'));
    expect(names, contains('Price calculator'));
    expect(names, contains('Commission platforms'));
    expect(names, contains('Materials / Shop Lists'));
    expect(names, contains('Services / Subscriptions'));
    expect(names, contains('Shop Lists'));
    // No section-name entries.
    expect(names, isNot(contains('Workflow')));
    expect(names, isNot(contains('Tools')));
    expect(names, isNot(contains('Works')));
    expect(names, isNot(contains('Shop')));

    // Custom Creator categories join the works block, after
    // Mixed Media / Others and before the shop block.
    final List<RouterDrawerDestination> withCustom =
        rootDestinationsWithCustomCategories(
          feedCategories: const [],
          creatorCategories: const [
            CustomCategoryDefinition(label: 'Stickers'),
          ],
        );
    final List<String?> customPaths = [
      for (final destination in withCustom) destination.path,
    ];
    final String customPath = customPaths.firstWhere(
      (path) => path?.startsWith('/creator/category/') ?? false,
    )!;
    expect(
      customPaths.indexOf('/mixed-media-others'),
      lessThan(customPaths.indexOf(customPath)),
    );
    expect(
      customPaths.indexOf(customPath),
      lessThan(customPaths.indexOf('/commission-platforms')),
    );
    expect(
      (withCustom.firstWhere((destination) => destination.path == customPath)
              as NamedRouterDrawerDestination)
          .group,
      'creator-works',
    );
  });
}
