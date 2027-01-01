import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1317 strip helper normalizes #/case/compound/dupes', () {
    expect(
      usefulStripGenericTags1317(
        ['rpg', 'avg', 'turn-based', '#gofurry', 'semilla', 'RPG'],
        section: 'Games',
      ),
      ['rpg', 'avg', 'turn-based'],
    );
    expect(
      usefulStripGenericTags1317(['gofurry semilla'], section: 'Art Sites'),
      ['art-sites'],
    );
  });

  test('§1317 repair runs even with §1291 version applied', () async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS useful_seed_state '
      '(seed_key TEXT PRIMARY KEY, applied_at TEXT NOT NULL)',
    );
    await db.customStatement(
      'INSERT INTO useful_seed_state (seed_key, applied_at) VALUES (?, ?)',
      [usefulTags1291Version, '2026-12-31T00:00:00'],
    );
    await db.customStatement(
      'INSERT INTO useful_pages (title, url, category, description, '
      'tags, section_kind, section_name, audience, nsfw, icon, '
      'created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'WildDream',
        'https://www.wilddream.net',
        'furry',
        'Galería.',
        '["gallery","gofurry","semilla"]',
        'sites',
        'Art Sites',
        'furry',
        0,
        '',
        '2026-12-31T00:00:00',
      ],
    );
    await db.customStatement(
      'INSERT INTO studio_resources_table (kind, title, url, category, '
      'nsfw, image_url, description, tags, platform, author, '
      'created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'game',
        'A Kobold Story',
        'https://example.com/kobold',
        'Games',
        0,
        '',
        'Juego.',
        '["rpg","avg","turn-based","gofurry","semilla"]',
        '',
        '',
        '2026-12-31T00:00:00',
        '2026-12-31T00:00:00',
      ],
    );
    await ensureDirectoryLinks1264(
      db,
      fetchPage: (url) async =>
          '<a href="/site/1"><strong>Site</strong><span>chat</span></a>',
    );
    final List<UsefulPage> pages = await UsefulPagesRepository(
      database: db,
    ).all();
    expect(pages.singleWhere((p) => p.title == 'WildDream').tags, [
      'gallery',
    ]);
    final List<StudioResource> resources = await Task6Repository(
      database: db,
    ).allResources();
    expect(
      resources.singleWhere((r) => r.title == 'A Kobold Story').tags,
      ['rpg', 'avg', 'turn-based'],
    );
    expect(
      pages.any(
        (p) => p.tags.contains('gofurry') || p.tags.contains('semilla'),
      ),
      isFalse,
    );
    expect(
      resources.any(
        (r) => r.tags.contains('gofurry') || r.tags.contains('semilla'),
      ),
      isFalse,
    );
  });
}
