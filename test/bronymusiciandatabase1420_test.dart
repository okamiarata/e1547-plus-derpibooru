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

  test('§1420 Brony Musician Database own Useful Pages entry', () async {
    final UsefulPage seed = bronyMusicianDatabase1420Page();
    expect(seed.title, 'The Brony Musician Database');
    expect(seed.url, 'https://bronymusiciandatabase.crd.co/');
    expect(seed.sectionKind, UsefulSectionKind.pages);
    expect(seed.sectionName, 'Music');
    expect(seed.audience, UsefulAudience.brony);
    expect(seed.category, UsefulPageCategory.brony);
    expect(seed.nsfw, isFalse);
    expect(seed.description, contains('músicos brony'));
    expect(seed.description, contains('Pony.fm'));
    expect(seed.tags, containsAll(['brony', 'musica', 'musicos', 'radio']));
    // §1291: never generic seed tags.
    expect(seed.tags, isNot(contains('gofurry')));
    expect(seed.tags, isNot(contains('semilla')));
    // Icon: automatic site favicon from its own host.
    expect(seed.icon, isNull);
    expect(
      usefulPageFaviconUrl(seed.url),
      'https://bronymusiciandatabase.crd.co/favicon.ico',
    );
    expect(seed.exportImages, [
      'https://bronymusiciandatabase.crd.co/favicon.ico',
    ]);
    expect(seed.matches('musicos brony'), isTrue);

    await ensureBronyMusicianDatabase1420(db);
    final List<UsefulPage> all = await pages.all();
    expect(all.length, 1);
    expect(all.single.title, seed.title);
    expect(all.single.sectionName, 'Music');
    expect(all.single.audience, UsefulAudience.brony);
    expect(all.single.tags, seed.tags);
    expect(all.single.description, seed.description);

    // Applied once: deleting it sticks, reopening adds none.
    await pages.delete(all.single.id!);
    await ensureBronyMusicianDatabase1420(db);
    expect(await pages.all(), isEmpty);
  });

  test('§1420 dedupe keeps Okami entry, any URL spelling', () async {
    await pages.insert(
      UsefulPage(
        title: 'Mi BMDb',
        url: 'http://www.bronymusiciandatabase.crd.co',
        sectionName: 'Music',
        audience: UsefulAudience.brony,
        description: 'Mi descripción',
        tags: const ['mio'],
      ),
    );
    await ensureBronyMusicianDatabase1420(db);
    final List<UsefulPage> all = await pages.all();
    expect(all.length, 1);
    expect(all.single.title, 'Mi BMDb');
    expect(all.single.description, 'Mi descripción');
    expect(all.single.tags, ['mio']);
  });
}
