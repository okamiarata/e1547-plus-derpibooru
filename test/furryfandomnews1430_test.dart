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

  test('§1430 Furry Fandom News own Useful Pages Podcasts entry', () async {
    final UsefulPage seed = furryFandomNews1430Page();
    expect(seed.title, contains('Furry Fandom News'));
    expect(seed.url, 'https://open.spotify.com/show/1q4thjSEYlDGrOsuXCY8EB');
    expect(seed.sectionKind, UsefulSectionKind.pages);
    expect(seed.sectionName, 'Podcasts');
    expect(seed.audience, UsefulAudience.furry);
    expect(seed.category, UsefulPageCategory.furry);
    expect(seed.nsfw, isFalse);
    expect(seed.description, contains('Global Furry Television'));
    expect(seed.tags, containsAll(['furry', 'podcast', 'noticias']));
    expect(seed.tags, isNot(contains('gofurry')));
    expect(seed.tags, isNot(contains('semilla')));
    expect(seed.icon, isNull);
    expect(usefulPageFaviconUrl(seed.url), 'https://open.spotify.com/favicon.ico');
    expect(seed.matches('podcast noticias'), isTrue);
    await ensureFurryFandomNews1430(db);
    final List<UsefulPage> all = await pages.all();
    expect(all.length, 1);
    expect(all.single.sectionName, 'Podcasts');
    await pages.delete(all.single.id!);
    await ensureFurryFandomNews1430(db);
    expect((await pages.all()).length, 0);
  });

  test('§1430 dedupe keeps Okami entry', () async {
    await pages.insert(UsefulPage(
      title: 'Mi podcast',
      url: 'https://open.spotify.com/show/1q4thjSEYlDGrOsuXCY8EB/',
      sectionName: 'Podcasts',
      audience: UsefulAudience.furry,
      description: 'Mi descripción',
      tags: const ['mio'],
    ));
    await ensureFurryFandomNews1430(db);
    final List<UsefulPage> all = await pages.all();
    expect(all.length, 1);
    expect(all.single.title, 'Mi podcast');
    expect(all.single.tags, ['mio']);
  });
}
