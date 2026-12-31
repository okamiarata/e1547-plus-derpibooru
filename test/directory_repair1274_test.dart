import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

const String _profile = '''
<img src="/media/site/abc.webp">
<a href="www.wilddream.net">Visit website</a>
<a href="/categories/gallery">Browse category</a>
''';

const String _gallery = '''
<a href="/site/105"><img src="/media/site/abc.webp">
<strong>WildDream</strong><p>Art site.</p></a>
''';

void main() {
  test('§1274 profile serves official link and own icon', () {
    final parsed = parseGoFurryProfile1274(_profile);
    expect(parsed.officialUrl, 'https://www.wilddream.net');
    expect(parsed.iconUrl, 'https://go-furry.com/media/site/abc.webp');
    final List<UsefulPage> pages = parseGoFurrySites1264(_gallery, 'Art Sites');
    expect(
      pages.single.icon?.value,
      'https://go-furry.com/media/site/abc.webp',
    );
  });

  test('§1274 seed duplicates collapse, official link lands', () async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    // Pre-§1269 concurrent seeding left untouched duplicates,
    // plus Okami's own WildDream entry the seed must yield to
    // only on URL collision after rewrite — here his entry is
    // a different site, so the seed row survives rewritten.
    for (int i = 0; i < 3; i++) {
      await db.customStatement(
        'INSERT INTO useful_pages (title, url, category, description, '
        'tags, section_kind, section_name, audience, nsfw, icon, '
        'created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'WildDream',
          'https://go-furry.com/site/105',
          'furry',
          'Enlace guardado en el directorio de GoFurry.',
          '["gofurry","semilla"]',
          'sites',
          'Art Sites',
          'furry',
          0,
          '',
          '2026-12-30T00:00:00',
        ],
      );
    }
    await ensureDirectoryLinks1264(
      db,
      fetchPage: (url) async => url.contains('/site/105') ? _profile : _gallery,
    );
    final List<UsefulPage> pages = await UsefulPagesRepository(
      database: db,
    ).all();
    final List<UsefulPage> wild = pages
        .where((p) => p.title == 'WildDream')
        .toList();
    expect(wild.length, 1);
    expect(wild.single.url, 'https://www.wilddream.net');
    expect(wild.single.icon?.value, 'https://go-furry.com/media/site/abc.webp');
    // Repair is once: a second open changes nothing.
    final int count = pages.length;
    await ensureDirectoryLinks1264(
      db,
      fetchPage: (url) async => url.contains('/site/105') ? _profile : _gallery,
    );
    expect((await UsefulPagesRepository(database: db).all()).length, count);
  });
}
