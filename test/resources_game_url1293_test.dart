import 'dart:io';

import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1293 game profile resolves to the game own store link', () {
    expect(
      parseGoFurryGameOfficial1293(
        '<a href="https://twitter.com/example">Twitter</a>'
        '<a href="https://example.itch.io/bonk">Play now</a>'
        '<a href="https://store.steampowered.com/app/4119610">Steam</a>',
      ),
      'https://example.itch.io/bonk',
    );
    expect(
      parseGoFurryGameOfficial1293(
        '<a href="https://example.com/game">Visit website</a>',
      ),
      'https://example.com/game',
    );
    expect(
      parseGoFurryGameOfficial1293(
        '<a href="https://discord.gg/example">Discord</a>',
      ),
      isNull,
    );
  });

  test('§1293 repair rewrites stored GoFurry game URL', () async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.customStatement(
      'INSERT INTO studio_resources_table (kind, title, url, '
      'description, category, tags, audience, nsfw, created_at, '
      'updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'game',
        'BONK THE BOYKISSER',
        'https://go-furry.com/games/247',
        'Juego de la lista de GoFurry Games; abre su ficha.',
        'Games',
        '["survival","gofurry","semilla"]',
        'furry',
        0,
        '2026-12-31T00:00:00',
        '2026-12-31T00:00:00',
      ],
    );
    await ensureDirectoryLinks1264(
      db,
      fetchPage: (url) async => url.contains('/games/247')
          ? '<a href="https://store.steampowered.com/app/4119610">'
                'Steam</a>'
          : '<a href="/site/1"><strong>Site</strong><span>chat</span></a>',
    );
    final List<StudioResource> resources = await Task6Repository(
      database: db,
    ).allResources();
    final StudioResource game = resources.singleWhere(
      (r) => r.title == 'BONK THE BOYKISSER',
    );
    expect(game.url, 'https://store.steampowered.com/app/4119610');
    expect(game.tags, isNot(contains('gofurry')));
  });

  test('§1293 resource detail URL clickable, browser button', () {
    final String source = File(
      'lib/studio/widget/task6.dart',
    ).readAsStringSync();
    expect(source, contains('Icons.open_in_browser'));
    expect(source, contains("context.tr('Open in browser')"));
    expect(source, contains('TextDecoration.underline'));
    expect(source, contains('onTap: () => launch(value)'));
  });
}
