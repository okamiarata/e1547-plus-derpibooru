import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

const String _page = '''
<a href="/games/collections/cozy-casual"><h3>Cozy</h3></a>
<a class="card" href="/games/204">
  <img src="https://shared.steamstatic.com/apps/2376750/header.jpg">
  <h3>Ancient Mind</h3><span>Metroidvania</span><span>ACT</span>
</a>
<a class="card" data-nsfw="true" href="https://go-furry.com/games/999">
  <img src="/media/cover.jpg">
  <strong>Adult Example</strong><span>FVN</span><span>NSFW</span>
</a>
<a href="/games/204"><h3>Ancient Mind duplicate</h3></a>
''';

void main() {
  late AppDatabase db;
  late Task6Repository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = Task6Repository(database: db);
  });
  tearDown(() => db.close());

  test('§1264 parser: one entry per game, NSFW mark kept', () {
    final List<StudioResource> games = parseGoFurryGames1264(_page);
    expect(games.length, 2);
    final StudioResource sfw = games.first;
    expect(sfw.title, 'Ancient Mind');
    expect(sfw.url, 'https://go-furry.com/games/204');
    expect(sfw.kind, ResourceKind.game);
    expect(sfw.category, 'Games');
    expect(sfw.nsfw, isFalse);
    expect(sfw.tags, containsAll(<String>['metroidvania', 'act']));
    expect(sfw.imageUrl, contains('2376750'));
    final StudioResource adult = games.last;
    expect(adult.nsfw, isTrue);
    expect(adult.imageUrl, 'https://go-furry.com/media/cover.jpg');
    expect(adult.tags, isNot(contains('nsfw')));
  });

  test('§1264 list replaces untouched directory card once', () async {
    await repo.saveResource(
      const StudioResource(
        kind: ResourceKind.game,
        title: 'GoFurry Games — Directorio de juegos',
        url: 'https://go-furry.com/games',
        category: 'Games',
        nsfw: true,
        tags: ['directorio', 'descubrimiento', 'semilla'],
      ),
    );
    await ensureGoFurryGames1264(db, fetchPage: () async => _page);
    List<StudioResource> resources = await repo.allResources();
    expect(resources.length, 2);
    expect(
      resources.where((r) => r.url == 'https://go-furry.com/games'),
      isEmpty,
    );
    // Applied once: a deleted game stays deleted.
    await repo.deleteResource(resources.first.id!);
    await ensureGoFurryGames1264(db, fetchPage: () async => _page);
    resources = await repo.allResources();
    expect(resources.length, 1);
  });

  test('§1264 failed fetch keeps card and retries', () async {
    await repo.saveResource(
      const StudioResource(
        kind: ResourceKind.game,
        title: 'GoFurry Games — Directorio de juegos',
        url: 'https://go-furry.com/games',
        category: 'Games',
        tags: ['directorio', 'semilla'],
      ),
    );
    await ensureGoFurryGames1264(
      db,
      fetchPage: () async => throw Exception('offline'),
    );
    expect((await repo.allResources()).length, 1);
    await ensureGoFurryGames1264(db, fetchPage: () async => _page);
    expect((await repo.allResources()).length, 2);
  });
}
