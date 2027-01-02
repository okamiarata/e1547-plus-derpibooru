import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late UsefulPagesRepository pages;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    pages = UsefulPagesRepository(database: db);
  });
  tearDown(() => db.close());

  test('§1423 Awoominati two own Useful Pages Music entries', () async {
    final List<UsefulPage> seeds = awoominatiRecords1423Pages();
    expect(seeds.length, 2);
    expect(seeds.map((UsefulPage p) => p.url), [
      'https://www.awoominatirecords.com/',
      'https://awoominati.bandcamp.com/',
    ]);
    for (final UsefulPage seed in seeds) {
      expect(seed.sectionKind, UsefulSectionKind.pages);
      expect(seed.sectionName, 'Music');
      expect(seed.audience, UsefulAudience.furry);
      expect(seed.category, UsefulPageCategory.furry);
      expect(seed.nsfw, isFalse);
      expect(seed.description, contains('Awoominati Records'));
      expect(seed.tags, containsAll(['furry', 'musica', 'sello']));
      expect(seed.tags, isNot(contains('gofurry')));
      expect(seed.tags, isNot(contains('semilla')));
      expect(seed.icon, isNull);
    }
    expect(
      usefulPageFaviconUrl(seeds.first.url),
      'https://www.awoominatirecords.com/favicon.ico',
    );
    expect(
      usefulPageFaviconUrl(seeds.last.url),
      'https://awoominati.bandcamp.com/favicon.ico',
    );
    expect(seeds.last.matches('bandcamp sello'), isTrue);

    await ensureBronyMusicianDatabase1420(db);
    await ensureAwoominatiRecords1423(db);
    final List<UsefulPage> all = await pages.all();
    expect(all.length, 3);
    expect(
      all.where((UsefulPage p) => p.title.contains('Awoominati')).length,
      2,
    );
    expect(all.every((UsefulPage p) => p.sectionName == 'Music'), isTrue);

    final UsefulPage bandcamp = all.firstWhere(
      (UsefulPage p) => p.url.contains('bandcamp'),
    );
    await pages.delete(bandcamp.id!);
    await ensureAwoominatiRecords1423(db);
    expect((await pages.all()).length, 2);
  });

  test('§1423 dedupe keeps Okami entry, any URL spelling', () async {
    await pages.insert(
      UsefulPage(
        title: 'Mi Awoominati',
        url: 'http://awoominatirecords.com',
        sectionName: 'Music',
        audience: UsefulAudience.furry,
        description: 'Mi descripción',
        tags: const ['mio'],
      ),
    );
    await ensureAwoominatiRecords1423(db);
    final List<UsefulPage> all = await pages.all();
    expect(all.length, 2);
    expect(all.map((UsefulPage p) => p.title), contains('Mi Awoominati'));
    expect(all.firstWhere((UsefulPage p) => p.title == 'Mi Awoominati').tags, [
      'mio',
    ]);
  });
}
