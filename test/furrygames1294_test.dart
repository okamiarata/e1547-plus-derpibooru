import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

const String _list = '''
<div class="game" data-genre="visual-novel romance">
  <a href="/en/games/Adastra.html"><img src="/assets/Adastra/thumbnail.jpg" alt="Adastra"></a>
  <h2><a href="/en/games/Adastra.html">Adastra</a></h2>
  <p>Adastra is a romance visual novel with sci-fi and political
  intrigue. This game may contain sensitive content.</p>
</div>
<div class="game" data-genre="platformer">
  <a href="/en/games/New_Game.html"><img src="/assets/New_Game/thumbnail.jpg" alt="New Game"></a>
  <h2><a href="/en/games/New_Game.html">New Game</a></h2>
  <p>A brand new platformer about a fox exploring a quiet valley
  full of old ruins and friendly neighbours.</p>
</div>
''';

void main() {
  test('§1294 parser: one entry per game, own data, NSFW mark', () {
    final List<StudioResource> games = parseFurryGames1294(_list);
    expect(games.length, 2);
    final StudioResource adastra = games.first;
    expect(adastra.title, 'Adastra');
    expect(adastra.url, 'https://furrygames.top/en/games/Adastra.html');
    expect(adastra.kind, ResourceKind.game);
    expect(adastra.category, 'Games');
    expect(adastra.nsfw, isTrue);
    expect(adastra.tags, containsAll(<String>['visual-novel', 'romance']));
    expect(adastra.tags, isNot(contains('furrygames')));
    expect(adastra.imageUrl, contains('Adastra/thumbnail.jpg'));
    expect(adastra.description, contains('romance visual novel'));
    expect(games.last.nsfw, isFalse);
  });

  test('§1294 official link: store wins, social never', () {
    expect(
      parseFurryGamesOfficial1294(
        '<a href="https://www.patreon.com/example">Patreon</a>'
        '<a href="https://example.itch.io/new-game">Get on itch.io</a>',
      ),
      'https://example.itch.io/new-game',
    );
    expect(
      parseFurryGamesOfficial1294(
        '<a href="https://twitter.com/example">Official Twitter</a>',
      ),
      isNull,
    );
  });

  test('§1294 merge complements without overwriting', () {
    const StudioResource existing = StudioResource(
      id: 1,
      kind: ResourceKind.game,
      title: 'Adastra',
      url: 'https://go-furry.com/games/10',
      description: 'Juego de la lista de GoFurry Games; abre su ficha.',
      category: 'Games',
      tags: ['fvn', 'gofurry', 'semilla'],
    );
    final StudioResource incoming = parseFurryGames1294(_list).first;
    final StudioResource merged = furryGamesMerge1294(existing, incoming);
    expect(merged.description, contains('romance visual novel'));
    expect(merged.tags, containsAll(<String>['fvn', 'visual-novel']));
    expect(merged.tags, isNot(contains('gofurry')));
    expect(merged.tags, isNot(contains('semilla')));
    expect(merged.nsfw, isTrue);
    expect(merged.imageUrl, contains('thumbnail.jpg'));
    // Directory URL stays until an official one complements it.
    expect(merged.url, 'https://go-furry.com/games/10');
    final StudioResource edited = existing.copyWith(
      description: 'Mi descripción propia de Okami.',
      url: 'https://echoproject.itch.io/adastra',
    );
    final StudioResource kept = furryGamesMerge1294(edited, incoming);
    expect(kept.description, 'Mi descripción propia de Okami.');
    expect(kept.url, 'https://echoproject.itch.io/adastra');
  });

  test('§1294 new games land, known games merge, once only', () async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final Task6Repository repo = Task6Repository(database: db);
    await repo.saveResource(
      const StudioResource(
        kind: ResourceKind.game,
        title: 'Adastra',
        url: 'https://echoproject.itch.io/adastra',
        description: 'Juego de la lista de GoFurry Games; abre su ficha.',
        category: 'Games',
        tags: ['fvn'],
      ),
    );
    Future<String> fetch(String url) async => url.contains('list.html')
        ? _list
        : '<a href="https://example.itch.io/new-game">Get on itch.io</a>';
    await ensureFurryGames1294(db, fetchPage: fetch);
    List<StudioResource> resources = await repo.allResources();
    expect(resources.length, 2);
    final StudioResource adastra = resources.singleWhere(
      (r) => r.title == 'Adastra',
    );
    expect(adastra.url, 'https://echoproject.itch.io/adastra');
    expect(adastra.description, contains('romance visual novel'));
    expect(adastra.tags, contains('visual-novel'));
    final StudioResource fresh = resources.singleWhere(
      (r) => r.title == 'New Game',
    );
    expect(fresh.url, 'https://example.itch.io/new-game');
    // Applied once: a deleted game stays deleted.
    await repo.deleteResource(fresh.id!);
    await ensureFurryGames1294(db, fetchPage: fetch);
    resources = await repo.allResources();
    expect(resources.length, 1);
  });
}
