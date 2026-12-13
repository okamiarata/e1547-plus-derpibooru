import 'dart:io';

import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Task 10 (§179): Downloads fills from the real surfaces —
/// record/upsert, automatic sync of what was already
/// downloaded/imported, delete with its own file, and the
/// tombstone that keeps a deleted row deleted.
void main() {
  late AppDatabase db;
  late StudioRepository repo;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = StudioRepository(database: db);
  });
  tearDown(() => db.close());

  test('§179 recordDownload dedupes by url and merges metadata', () async {
    final int first = await repo.recordDownload(
      const StudioDownload(
        category: DownloadCategory.posts,
        title: '7.png',
        source: 'e621.net',
        url: 'https://cdn.example/7.png',
        metadata: {'status': 'queued', 'tags': 'wolf'},
      ),
    );
    final int again = await repo.recordDownload(
      const StudioDownload(
        category: DownloadCategory.posts,
        title: '7.png',
        url: 'https://cdn.example/7.png',
        filePath: '/Pictures/FluffyHoof/7.png',
        metadata: {'status': 'downloaded', 'own_file': true},
      ),
    );
    expect(again, first);
    final StudioDownload row = (await repo.allDownloads()).single;
    expect(row.metadata['status'], 'downloaded');
    expect(row.metadata['tags'], 'wolf');
    expect(row.filePath, '/Pictures/FluffyHoof/7.png');
    expect(row.source, 'e621.net');
  });

  test(
    '§179 sync fills feeds/wikis/fanfics/characters once, no dupes',
    () async {
      await repo.setFeedMarkFields(
        'https://example.com/article',
        saved: true,
        content: '<p>body</p>',
        title: 'Feed article',
        feedTitle: 'Example feed',
        imageUrl: 'https://example.com/a.jpg',
      );
      await repo.setFeedMarkFields(
        'https://en.wikipedia.org/wiki/Wolf',
        saved: true,
        content: '{"blocks":[]}',
        title: 'Wolf',
        feedTitle: 'Wikipedia',
      );
      await repo.setFeedMarkFields('journal:3', saved: true, title: 'Note');
      final CharacterRepository characters = CharacterRepository(database: db);
      final int storyId = await characters.insertStory(
        CharacterStory(
          title: 'Imported fic',
          source: 'fimfiction',
          sourceUrl: 'https://www.fimfiction.net/story/1/x',
          externalId: '1',
          author: 'Someone',
          wordCount: 1234,
        ),
      );
      final int characterId = await characters.insert(
        StudioCharacter(
          name: 'Imported char',
          profileSource: 'f-list.net',
          species: 'wolf',
          images: [CharacterImage.url('https://example.com/c.png')],
        ),
      );

      await repo.syncDownloadsFromExisting();
      await repo.syncDownloadsFromExisting();

      final List<StudioDownload> all = await repo.allDownloads();
      expect(all, hasLength(4));
      expect(
        (await repo.allDownloads(DownloadCategory.feeds)).single.title,
        'Feed article',
      );
      final StudioDownload wiki = (await repo.allDownloads(
        DownloadCategory.wikis,
      )).single;
      expect(wiki.title, 'Wolf');
      expect(wiki.markKey, 'https://en.wikipedia.org/wiki/Wolf');
      final StudioDownload fic = (await repo.allDownloads(
        DownloadCategory.fanfics,
      )).single;
      expect(fic.localId, storyId);
      expect(fic.metadata['author'], 'Someone');
      expect(fic.metadata['word_count'], 1234);
      final StudioDownload character = (await repo.allDownloads(
        DownloadCategory.characters,
      )).single;
      expect(character.localId, characterId);
      expect(character.imageUrl, 'https://example.com/c.png');

      // Deleting the fanfic download keeps the story and the
      // sync does not resurrect the row.
      await repo.deleteDownload(fic.id!);
      await repo.syncDownloadsFromExisting();
      expect(await repo.allDownloads(DownloadCategory.fanfics), isEmpty);
      expect(await characters.getStory(storyId), isNotNull);

      // Deleting a feed download drops its offline copy too.
      final StudioDownload feed = (await repo.allDownloads(
        DownloadCategory.feeds,
      )).single;
      await repo.deleteDownload(feed.id!);
      final FeedMark? mark = await repo.getFeedMark(
        'https://example.com/article',
      );
      expect(mark?.saved ?? false, isFalse);
      expect(mark?.content, isNull);
      await repo.syncDownloadsFromExisting();
      expect(await repo.allDownloads(DownloadCategory.feeds), isEmpty);

      // Downloading it again clears the tombstone.
      await repo.recordDownload(
        const StudioDownload(
          category: DownloadCategory.feeds,
          title: 'Feed article',
          url: 'https://example.com/article',
          metadata: {'mark_key': 'https://example.com/article'},
        ),
      );
      expect(
        (await repo.allDownloads(DownloadCategory.feeds)).single.id,
        feed.id,
      );
    },
  );

  test('§179 delete removes only its own file', () async {
    final Directory dir = await Directory.systemTemp.createTemp('dl179');
    addTearDown(() => dir.delete(recursive: true));
    final File own = File('${dir.path}/own.png')..writeAsStringSync('own');
    final File users = File('${dir.path}/users.png')
      ..writeAsStringSync('users');
    final int ownId = await repo.recordDownload(
      StudioDownload(
        category: DownloadCategory.posts,
        title: 'own.png',
        url: 'https://cdn.example/own.png',
        filePath: own.path,
        metadata: const {'own_file': true, 'file_name': 'own.png'},
      ),
    );
    final int usersId = await repo.recordDownload(
      StudioDownload(
        category: DownloadCategory.fanfics,
        title: 'book',
        filePath: users.path,
        metadata: const {'dedupe_key': 'story:99'},
      ),
    );
    await repo.deleteDownload(ownId);
    await repo.deleteDownload(usersId);
    expect(await own.exists(), isFalse);
    expect(await users.exists(), isTrue);
    expect(await repo.allDownloads(), isEmpty);
  });

  test('§179 importing a fanfic fills Downloads with full info', () async {
    final CharacterRepository characters = CharacterRepository(database: db);
    final FanficImportResult result = await importFanfic(
      characters,
      const FanficStory(
        externalId: '42',
        title: 'A fic',
        author: 'Author',
        source: 'fimfiction',
        sourceUrl: 'https://www.fimfiction.net/story/42/a-fic',
        rating: 'Mature',
        wordCount: 5000,
        tags: ['wolf'],
        chapters: [FanficChapterMeta(externalId: '1', title: 'One')],
      ),
    );
    final StudioDownload row = (await repo.allDownloads(
      DownloadCategory.fanfics,
    )).single;
    expect(row.title, 'A fic');
    expect(row.localId, result.storyId);
    expect(row.metadata['author'], 'Author');
    expect(row.metadata['chapters'], 1);
    expect(row.metadata['tags'], ['wolf']);
    expect(row.nsfw, isTrue);
  });
}
