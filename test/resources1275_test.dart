import 'dart:io';

import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1275 game cover fills card, other icons stay icons', () {
    const StudioResource game = StudioResource(
      kind: ResourceKind.game,
      title: 'Ancient Mind',
      url: 'https://go-furry.com/games/204',
      category: 'Games',
      imageUrl: 'https://shared.steamstatic.com/apps/2376750/header.jpg',
      tags: ['metroidvania', 'gofurry', 'semilla'],
    );
    expect(game.coverFillsCard1275, isTrue);

    const StudioResource gameNoCover = StudioResource(
      kind: ResourceKind.game,
      title: 'No cover',
      url: 'https://go-furry.com/games/1',
    );
    expect(gameNoCover.coverFillsCard1275, isFalse);

    const StudioResource tool = StudioResource(
      kind: ResourceKind.tool,
      title: 'Tool',
      url: 'https://example.com',
      imageUrl: 'https://example.com/icon.png',
    );
    expect(tool.coverFillsCard1275, isFalse);
  });

  test('§1275 card and detail paint cover filling, not 64px', () {
    final String src = File(
      'lib/studio/widget/task6.dart',
    ).readAsStringSync();
    expect(src, contains('r.coverFillsCard1275'));
    expect(src, contains('SizedBox.expand'));
    expect(src, contains('fit: BoxFit.cover'));
    // §601 icon path for other kinds stays.
    expect(src, contains('width: 64'));
    expect(src, contains('SiteLinkFavicon'));
  });
}
