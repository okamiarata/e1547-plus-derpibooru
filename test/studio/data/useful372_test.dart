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

  test('§372 structure persists: section, name, audience, NSFW', () async {
    expect(db.schemaVersion, 54);
    await pages.insert(
      UsefulPage(
        title: 'A',
        url: 'https://example.com/a',
        sectionKind: UsefulSectionKind.pages,
        sectionName: 'Marked section',
        audience: UsefulAudience.brony,
        nsfw: true,
        tags: const ['x'],
        description: 'd',
      ),
    );
    final UsefulPage page = (await pages.all()).single;
    expect(page.sectionKind, UsefulSectionKind.pages);
    expect(page.effectiveCategory, 'Marked section');
    expect(page.audience, UsefulAudience.brony);
    expect(page.nsfw, isTrue);
    expect(page.matches('brony marked'), isTrue);
  });

  test('§372 unified import routes Tools to Resources', () async {
    final parsed = parseUsefulImport('''
[
 {"title":"Site","url":"example.com/site","section":"sites",
  "category":"Marked category","audience":"furry"},
 {"title":"Page","url":"example.com/page","section":"pages",
  "section_name":"Marked section","audience":"general","nsfw":"yes"},
 {"title":"Tooly","url":"example.com/tool","section":"sites",
  "category":"Tools","tags":["draw"],"description":"A tool"}
]
''');
    expect(parsed.pages.length, 2);
    expect(parsed.resources.length, 1);
    expect(parsed.resources.single.kind, ResourceKind.tool);
    expect(parsed.pages.first.effectiveCategory, 'Marked category');
    expect(parsed.pages.last.nsfw, isTrue);
    await repo.importUsefulPages(parsed.pages);
    await repo.importResources(parsed.resources);
    expect((await pages.all()).length, 2);
    expect((await repo.allResources()).single.kind, ResourceKind.tool);
  });

  test('§372 gradual re-import updates, never duplicates/blanks', () async {
    var parsed = parseUsefulImport(
      '[{"title":"Site","url":"https://example.com/s","section":"sites",'
      '"category":"Marked"}]',
    );
    var result = await repo.importUsefulPages(parsed.pages);
    expect(result.added, 1);
    // Later update adds description/tags/NSFW/audience.
    parsed = parseUsefulImport(
      '[{"title":"Site","url":"https://example.com/s","section":"sites",'
      '"category":"Marked","description":"Now described",'
      '"tags":["new"],"nsfw":true,"audience":"furry"}]',
    );
    result = await repo.importUsefulPages(parsed.pages);
    expect(result.added, 0);
    expect(result.updated, 1);
    UsefulPage page = (await pages.all()).single;
    expect(page.description, 'Now described');
    expect(page.tags, ['new']);
    expect(page.nsfw, isTrue);
    expect(page.audience, UsefulAudience.furry);
    // A bare re-import does not blank saved metadata.
    parsed = parseUsefulImport(
      '[{"title":"Site","url":"https://example.com/s","section":"sites"}]',
    );
    await repo.importUsefulPages(parsed.pages);
    page = (await pages.all()).single;
    expect(page.description, 'Now described');
    expect(page.tags, ['new']);
    expect(page.nsfw, isTrue);
    expect((await pages.all()).length, 1);
  });

  test('§372 PDF snapshot seeds pages and Tools once', () async {
    expect(usefulPageSections372.length, 19);
    expect(usefulPageSections372.first, 'Wiki');
    expect(usefulPageSections372.last, 'Fun Websites');
    await ensureUsefulSeed372(db);
    final List<UsefulPage> seeded = await pages.all();
    expect(seeded.length, 62);
    expect(seeded.first.title, 'WikiFur');
    expect(seeded.first.sectionName, 'Wiki');
    expect(seeded.first.audience, UsefulAudience.furry);
    expect(
      seeded.every(
        (p) =>
            p.sectionKind == UsefulSectionKind.pages &&
            p.description.isEmpty &&
            p.tags.isEmpty &&
            !p.nsfw,
      ),
      isTrue,
    );
    expect(seeded.where((p) => p.audience == UsefulAudience.brony), isEmpty);
    expect(
      seeded
          .where((p) => p.sectionName == 'Fun Websites')
          .every((p) => p.audience == UsefulAudience.general),
      isTrue,
    );
    expect(
      seeded.singleWhere((p) => p.title == 'Furry Times').url,
      'https://furrytimes.net/',
    );
    final List<StudioResource> tools = await repo.allResources();
    expect(tools.length, 4);
    expect(
      tools.every(
        (r) =>
            r.kind == ResourceKind.tool &&
            r.category == 'Tools' &&
            r.audience == UsefulAudience.furry &&
            r.description.isEmpty &&
            r.tags.isEmpty &&
            !r.nsfw,
      ),
      isTrue,
    );
    // Deleting a seeded link sticks: reopening does not reseed.
    await pages.delete(seeded.first.id!);
    await ensureUsefulSeed372(db);
    expect((await pages.all()).length, 61);
    expect((await repo.allResources()).length, 4);
  });

  test('§372 resources gradual update keeps one row', () async {
    var parsed = parseResourcesImport(
      '[{"title":"Tooly","url":"https://example.com/t","category":"Tools"}]',
    );
    var result = await repo.importResources(parsed.resources);
    expect(result.added, 1);
    parsed = parseResourcesImport(
      '[{"title":"Tooly","url":"https://example.com/t","category":"Tools",'
      '"description":"d","tags":["a"],"nsfw":true,"audience":"brony"}]',
    );
    result = await repo.importResources(parsed.resources);
    expect(result.added, 0);
    expect(result.updated, 1);
    final StudioResource r = (await repo.allResources()).single;
    expect(r.kind, ResourceKind.tool);
    expect(r.description, 'd');
    expect(r.audience, UsefulAudience.brony);
    expect(r.nsfw, isTrue);
  });
}
