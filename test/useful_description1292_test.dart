import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1292 directory cards carry the page own description', () {
    final List<UsefulPage> pages = parseGoFurrySites1264(
      '<a href="/site/324"><strong>Barq</strong>'
          '<p>Chat and meet nearby furries with this mobile app.</p></a>'
          '<a href="/site/105"><strong>WildDream</strong>'
          '<p>Art gallery and comics by furry artists worldwide.</p></a>',
      'Art Sites',
    );
    expect(
      pages.first.description,
      'Chat and meet nearby furries with this mobile app.',
    );
    expect(
      pages.last.description,
      'Art gallery and comics by furry artists worldwide.',
    );
    for (final UsefulPage p in pages) {
      expect(p.description, isNot(contains('directorio de GoFurry')));
      expect(p.description, isNot(contains('enlace')));
    }
    expect(
      parsePageMetaDescription1292(
        '<meta property="og:description" '
        'content="The official WildDream art gallery home.">',
      ),
      'The official WildDream art gallery home.',
    );
  });

  test('§1292 repair replaces stored generic descriptions', () async {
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
        'Enlace guardado en el directorio de GoFurry, en la '
            'sección Communities.',
        '["art-sites"]',
        'sites',
        'Art Sites',
        'furry',
        0,
        '',
        '2026-12-31T00:00:00',
      ],
    );
    await ensureDirectoryLinks1264(
      db,
      fetchPage: (url) async => url.contains('wilddream')
          ? '<meta name="description" '
                'content="WildDream is an art gallery for furry artists.">'
          : '<a href="/site/1"><strong>Site</strong><span>chat</span></a>',
    );
    final List<UsefulPage> pages = await UsefulPagesRepository(
      database: db,
    ).all();
    final UsefulPage wild = pages.singleWhere((p) => p.title == 'WildDream');
    expect(
      wild.description,
      'WildDream is an art gallery for furry artists.',
    );
  });
}
