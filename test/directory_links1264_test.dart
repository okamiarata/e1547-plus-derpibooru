import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

const String _goFurry = '''
<a href="/site/324"><img src="/media/barq.webp"><strong>Barq</strong>
<p>Community app.</p></a>
<a href="https://go-furry.com/site/9"><strong>Adult Toys Example</strong>
<p>Adult toys shop.</p></a>
<a href="/categories/community">Communities</a>
''';

const String _furryGuides = '''
<a href="https://example.com/shop"><h3>Example Shop</h3></a>
<p>Apparel.</p>
<a href="/directory/makers/example-studio">
<img alt="Example Studio logo"><span>Open</span></a>
<a href="https://furryguides.com/directory">Directory</a>
<a href="https://example.com/spot"><h3>Your shop here</h3></a>
''';

void main() {
  test('§1264 GoFurry stored links, NSFW mark kept', () {
    final List<UsefulPage> pages = parseGoFurrySites1264(
      _goFurry,
      'Communities',
    );
    expect(pages.length, 2);
    expect(pages.first.title, 'Barq');
    expect(pages.first.url, 'https://go-furry.com/site/324');
    expect(pages.first.sectionName, 'Communities');
    expect(pages.first.nsfw, isFalse);
    expect(pages.last.nsfw, isTrue);
  });

  test('§1264 FurryGuides stored links, directory itself out', () {
    final List<UsefulPage> pages = parseFurryGuidesLinks1264(
      _furryGuides,
      'Markets / Shops',
    );
    expect(pages.length, 2);
    expect(pages.first.url, 'https://example.com/shop');
    expect(pages.last.title, 'Example Studio');
    expect(
      pages.last.url,
      'https://furryguides.com/directory/makers/example-studio',
    );
  });

  test('§1264 links replace untouched directory cards once', () async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await ensureUsefulSeed1187(db);
    await ensureDirectoryLinks1264(
      db,
      fetchPage: (url) async =>
          url.contains('go-furry.com') ? _goFurry : _furryGuides,
    );
    final List<UsefulPage> pages = await UsefulPagesRepository(
      database: db,
    ).all();
    final List<String> urls = [for (final UsefulPage p in pages) p.url];
    expect(urls, contains('https://go-furry.com/site/324'));
    expect(urls, contains('https://example.com/shop'));
    expect(urls, isNot(contains('https://go-furry.com/')));
    expect(urls, isNot(contains('https://furryguides.com/directory')));
    // Conventions index + Tool4Furry stay.
    expect(
      urls,
      contains('https://furryguides.com/conventions/all-conventions'),
    );
    expect(urls, contains('https://tool4furry.com/'));
    final int count = pages.length;
    await ensureDirectoryLinks1264(
      db,
      fetchPage: (url) async =>
          url.contains('go-furry.com') ? _goFurry : _furryGuides,
    );
    expect((await UsefulPagesRepository(database: db).all()).length, count);
  });

  test('§1264 all eight GoFurry categories land, not only games', () async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final List<String> requested = [];
    await ensureDirectoryLinks1264(
      db,
      fetchPage: (url) async {
        if (!url.contains('go-furry.com')) return _furryGuides;
        final String slug = url.split('/').last;
        // §1274 repair also fetches each /site/<id> profile;
        // only category pages count here.
        if (!goFurrySiteCategories1264.containsKey(slug)) {
          return '<p>Profile.</p>';
        }
        requested.add(slug);
        final int id = 1000 + requested.length;
        return '<a href="/site/$id"><strong>Site $slug</strong>'
            '<p>Entry.</p></a>';
      },
    );
    // Every category page is read, in map order.
    expect(requested, goFurrySiteCategories1264.keys.toList());
    final List<UsefulPage> pages = await UsefulPagesRepository(
      database: db,
    ).all();
    final Map<String, String> sectionByTitle = {
      for (final UsefulPage p in pages) p.title: p.sectionName,
    };
    for (final MapEntry<String, String> category
        in goFurrySiteCategories1264.entries) {
      expect(
        sectionByTitle['Site ${category.key}'],
        category.value,
        reason: category.key,
      );
    }
  });
}
