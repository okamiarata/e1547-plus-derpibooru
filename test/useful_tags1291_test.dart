import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1291 directory cards carry own tags, never generic', () {
    final List<UsefulPage> pages = parseGoFurrySites1264(
      '<a href="/site/324"><strong>Barq</strong>'
          '<span>chat</span><span>mobile app</span></a>'
          '<a href="/site/105"><strong>WildDream</strong>'
          '<span>gallery</span><span>comics</span></a>',
      'Art Sites',
    );
    expect(pages.first.tags, containsAll(['art-sites', 'chat', 'mobile app']));
    expect(pages.last.tags, containsAll(['art-sites', 'gallery', 'comics']));
    expect(pages.first.tags, isNot(pages.last.tags));
    for (final UsefulPage p in pages) {
      expect(p.tags, isNot(contains('gofurry')));
      expect(p.tags, isNot(contains('semilla')));
    }
    for (final UsefulPage p in usefulSeedPages1187()) {
      expect(p.tags, isNot(contains('semilla')), reason: p.title);
      expect(p.tags, isNotEmpty, reason: p.title);
    }
  });

  test('§1291 repair strips generic tags from stored rows', () async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.customStatement(
      'INSERT INTO useful_pages (title, url, category, description, '
      'tags, section_kind, section_name, audience, nsfw, icon, '
      'created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'WildDream',
        'https://www.wilddream.net',
        'furry',
        'Enlace guardado en el directorio de GoFurry.',
        '["gofurry","semilla"]',
        'sites',
        'Art Sites',
        'furry',
        0,
        '',
        '2026-12-31T00:00:00',
      ],
    );
    await db.customStatement(
      'INSERT INTO useful_pages (title, url, category, description, '
      'tags, section_kind, section_name, audience, nsfw, icon, '
      'created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'Confuror',
        'https://www.confuror.org/',
        'furry',
        'Convención.',
        '["convencion","mexico","semilla"]',
        'sites',
        'Conventions',
        'furry',
        0,
        '',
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
    final UsefulPage wild = pages.singleWhere((p) => p.title == 'WildDream');
    expect(wild.tags, ['art-sites']);
    final UsefulPage con = pages.singleWhere((p) => p.title == 'Confuror');
    expect(con.tags, ['convencion', 'mexico']);
    expect(
      pages.any(
        (p) => p.tags.contains('gofurry') || p.tags.contains('semilla'),
      ),
      isFalse,
    );
  });
}
