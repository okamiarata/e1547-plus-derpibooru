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

  test('§1422 Brony Musician Directory beside the database', () async {
    final UsefulPage seed = bronyMusicianDirectory1422Page();
    expect(seed.title, 'Brony Musician Directory');
    expect(seed.url, 'https://bronymusiciandirectory.blogspot.com/');
    expect(seed.sectionKind, UsefulSectionKind.pages);
    expect(seed.sectionName, 'Music');
    expect(seed.audience, UsefulAudience.brony);
    expect(seed.category, UsefulPageCategory.brony);
    expect(seed.nsfw, isFalse);
    expect(seed.description, contains('músicos brony'));
    expect(seed.description, contains('The Brony Musician Database'));
    expect(seed.tags, containsAll(['brony', 'musica', 'musicos', 'directorio']));
    expect(seed.tags, isNot(contains('gofurry')));
    expect(seed.tags, isNot(contains('semilla')));
    expect(seed.icon, isNull);
    expect(
      usefulPageFaviconUrl(seed.url),
      'https://bronymusiciandirectory.blogspot.com/favicon.ico',
    );
    expect(seed.matches('directorio musicos'), isTrue);

    await ensureBronyMusicianDatabase1420(db);
    await ensureBronyMusicianDirectory1422(db);
    final List<UsefulPage> all = await pages.all();
    expect(all.length, 2);
    expect(
      all.map((UsefulPage p) => p.title),
      containsAll(['The Brony Musician Database', 'Brony Musician Directory']),
    );
    expect(all.every((UsefulPage p) => p.sectionName == 'Music'), isTrue);

    final UsefulPage directory = all.firstWhere(
      (UsefulPage p) => p.title == 'Brony Musician Directory',
    );
    await pages.delete(directory.id!);
    await ensureBronyMusicianDirectory1422(db);
    expect((await pages.all()).length, 1);
  });

  test('§1422 dedupe keeps Okami entry, any URL spelling', () async {
    await pages.insert(
      UsefulPage(
        title: 'Mi BMD',
        url: 'http://www.bronymusiciandirectory.blogspot.com',
        sectionName: 'Music',
        audience: UsefulAudience.brony,
        description: 'Mi descripción',
        tags: const ['mio'],
      ),
    );
    await ensureBronyMusicianDirectory1422(db);
    final List<UsefulPage> all = await pages.all();
    expect(all.length, 1);
    expect(all.single.title, 'Mi BMD');
    expect(all.single.tags, ['mio']);
  });
}
