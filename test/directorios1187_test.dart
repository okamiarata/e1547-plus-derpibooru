import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late Task6Repository repo;
  late UsefulPagesRepository pages;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = Task6Repository(database: db);
    pages = UsefulPagesRepository(database: db);
  });
  tearDown(() => db.close());

  test('§1187 directory seeds land once, in their surfaces', () async {
    await ensureUsefulSeed372(db);
    final int pages372 = (await pages.all()).length;
    final int resources372 = (await repo.allResources()).length;
    await ensureUsefulSeed1187(db);
    final List<UsefulPage> all = await pages.all();
    // §1291: no generic seed tag; seeds identified by URL.
    expect(all.any((p) => p.tags.contains('semilla')), isFalse);
    final Set<String> seedUrls = {
      for (final UsefulPage p in usefulSeedPages1187()) p.url,
    };
    final List<UsefulPage> seeded = all
        .where((p) => seedUrls.contains(p.url))
        .toList();
    expect(all.length, pages372 + 7);
    expect(seeded.length, 7);
    expect(
      seeded.every(
        (p) =>
            p.sectionKind == UsefulSectionKind.sites &&
            p.audience == UsefulAudience.furry &&
            p.description.isNotEmpty &&
            p.tags.length > 2,
      ),
      isTrue,
    );
    UsefulPage byTitle(String title) =>
        seeded.singleWhere((p) => p.title == title);
    expect(
      byTitle('FurryGuides — Directorio de creadores').sectionName,
      'Directories',
    );
    final UsefulPage conventions = byTitle('FurryGuides — Convenciones');
    expect(conventions.sectionName, 'Conventions');
    expect(conventions.description, contains('calendario'));
    expect(conventions.description, contains('sitio oficial'));
    // Mexican conventions seed with official sites, no dates.
    for (final String title in ['Confuror', 'FurCan', 'Garras Abiertas']) {
      final UsefulPage con = byTitle(title);
      expect(con.sectionName, 'Conventions');
      expect(con.description, contains('México'));
      expect(con.description, isNot(matches(RegExp(r'\b20\d\d\b'))));
    }
    expect(seeded.where((p) => p.title.contains('Expofur')), isEmpty);
    // GoFurry carries the NSFW mark for its adult mode.
    expect(byTitle('GoFurry').nsfw, isTrue);
    expect(byTitle('Tool4Furry').sectionName, 'Tools');
    expect(byTitle('Tool4Furry').nsfw, isFalse);

    final List<StudioResource> resources = await repo.allResources();
    // §1264: no single GoFurry directory card; the games
    // list itself lands via ensureGoFurryGames1264.
    expect(resources.length, resources372 + 1);
    expect(
      resources.where((r) => r.url == 'https://go-furry.com/games'),
      isEmpty,
    );
    // Tool4Furry is the same card in Tools and Resources.
    final StudioResource tool = resources.singleWhere(
      (r) => r.title == 'Tool4Furry',
    );
    expect(tool.kind, ResourceKind.tool);
    expect(tool.category, 'Tools');
    expect(tool.description, byTitle('Tool4Furry').description);
    expect(tool.tags, byTitle('Tool4Furry').tags);

    // Applied once: deleting a seed sticks, reopening adds none.
    await pages.delete(byTitle('GoFurry').id!);
    await ensureUsefulSeed1187(db);
    expect((await pages.all()).length, pages372 + 6);
    expect((await repo.allResources()).length, resources372 + 1);
  });

  test('§1187 dedupe keeps Okami entry, any URL spelling', () async {
    await pages.insert(
      UsefulPage(
        title: 'Mi Tool4Furry',
        url: 'http://www.tool4furry.com',
        sectionName: 'Tools',
        audience: UsefulAudience.furry,
        description: 'Mi descripción',
        tags: const ['mio'],
      ),
    );
    await repo.saveResource(
      const StudioResource(
        kind: ResourceKind.game,
        title: 'Mis juegos',
        url: 'https://www.go-furry.com/games/',
        category: 'Games',
      ),
    );
    await ensureUsefulSeed1187(db);
    final List<UsefulPage> all = await pages.all();
    expect(all.where((p) => p.url.contains('tool4furry')).length, 1);
    expect(
      all.singleWhere((p) => p.title == 'Mi Tool4Furry').description,
      'Mi descripción',
    );
    final List<StudioResource> resources = await repo.allResources();
    expect(
      resources.where((r) => r.url.contains('go-furry.com/games')).length,
      1,
    );
    // The other seeds still arrive.
    expect(all.any((p) => p.tags.contains('semilla')), isFalse);
    expect(resources.where((r) => r.title == 'Tool4Furry').length, 1);
  });

  test('§1187 no seed URL duplicates the §372 snapshot', () {
    final Set<String> urls372 = {
      for (final UsefulPage p in usefulSeedPages372())
        usefulSeed1187NormalizeUrl(p.url),
      for (final StudioResource r in usefulSeedTools372())
        usefulSeed1187NormalizeUrl(r.url),
    };
    for (final UsefulPage p in usefulSeedPages1187()) {
      expect(urls372, isNot(contains(usefulSeed1187NormalizeUrl(p.url))));
    }
    for (final StudioResource r in usefulSeedResources1187()) {
      expect(urls372, isNot(contains(usefulSeed1187NormalizeUrl(r.url))));
    }
    expect(
      usefulSeed1187NormalizeUrl('HTTPS://www.Example.com/'),
      'example.com',
    );
  });
}
