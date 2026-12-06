import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Minimal [QueryExecutorUser] so a bare executor can be opened
/// for the v11 → v12 upgrade test below.
class _MigrationTestUser extends QueryExecutorUser {
  @override
  int get schemaVersion => 12;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

void main() {
  group('PublishedWorkKind', () {
    test('artTrade round-trips through the database row', () {
      expect(
        PublishedWorkKind.fromName('artTrade'),
        PublishedWorkKind.artTrade,
      );
      expect(
        PublishedWorkKind.fromName('commission'),
        PublishedWorkKind.commission,
      );
      expect(PublishedWorkKind.fromName('artwork'), PublishedWorkKind.artwork);
      final ManualPublishedWork manual = ManualPublishedWork(
        host: 'e621.net',
        postId: 42,
        kind: PublishedWorkKind.artTrade,
        title: 'Trade with Luna',
        url: 'https://e621.net/posts/42',
      );
      final ManualPublishedWork restored = ManualPublishedWork.fromRow(
        manual.toJson(),
      );
      expect(restored.kind, PublishedWorkKind.artTrade);
      expect(restored.host, 'e621.net');
      expect(restored.postId, 42);
      expect(restored.title, 'Trade with Luna');
      expect(restored.url, 'https://e621.net/posts/42');
      expect(restored.isLocalFile, isFalse);
    });

    test('a local file only has no host, post id or url', () {
      final ManualPublishedWork manual = ManualPublishedWork(
        title: 'Local sketch',
        localFile: '123_sketch.png',
      );
      expect(manual.isLocalFile, isTrue);
      expect(manual.host, isEmpty);
      expect(manual.postId, isNull);
      expect(manual.url, isEmpty);
      expect(
        ManualPublishedWork.fromRow(manual.toJson()).localFile,
        '123_sketch.png',
      );
    });
  });

  group('studio links helpers', () {
    test(
      'uploaderSearchTag is user: on Danbooru hosts, uploader: elsewhere',
      () {
        expect(uploaderSearchTag('e621.net', 'okamiarata'), 'user:okamiarata');
        expect(uploaderSearchTag('e926.net', 'okamiarata'), 'user:okamiarata');
        expect(uploaderSearchTag('blep.art', 'okamiarata'), 'user:okamiarata');
        expect(
          uploaderSearchTag('https://e621.net', 'okamiarata'),
          'user:okamiarata',
        );
        expect(
          uploaderSearchTag('derpibooru.org', 'okamiarata'),
          'uploader:okamiarata',
        );
        expect(
          uploaderSearchTag('tantabus.ai', 'okamiarata'),
          'uploader:okamiarata',
        );
        expect(
          uploaderSearchTag('furaffinity.net', 'okamiarata'),
          'uploader:okamiarata',
        );
      },
    );

    test('parsePublishedPostUrl recognises every supported host', () {
      expect(parsePublishedPostUrl('https://derpibooru.org/images/3942193'), (
        host: 'derpibooru.org',
        postId: 3942193,
        url: 'https://derpibooru.org/images/3942193',
      ));
      expect(
        parsePublishedPostUrl(
          'https://www.derpibooru.org/images/1/slug?x=1#frag',
        ),
        (
          host: 'derpibooru.org',
          postId: 1,
          url: 'https://derpibooru.org/images/1',
        ),
      );
      expect(parsePublishedPostUrl('https://furbooru.org/images/7'), (
        host: 'furbooru.org',
        postId: 7,
        url: 'https://furbooru.org/images/7',
      ));
      expect(parsePublishedPostUrl('https://ponybooru.org/images/8'), (
        host: 'ponybooru.org',
        postId: 8,
        url: 'https://ponybooru.org/images/8',
      ));
      expect(parsePublishedPostUrl('https://tantabus.ai/images/9'), (
        host: 'tantabus.ai',
        postId: 9,
        url: 'https://tantabus.ai/images/9',
      ));
      expect(parsePublishedPostUrl('https://e621.net/posts/123'), (
        host: 'e621.net',
        postId: 123,
        url: 'https://e621.net/posts/123',
      ));
      expect(parsePublishedPostUrl('https://e926.net/posts/124/slug'), (
        host: 'e926.net',
        postId: 124,
        url: 'https://e926.net/posts/124',
      ));
      expect(parsePublishedPostUrl('https://blep.art/posts/125'), (
        host: 'blep.art',
        postId: 125,
        url: 'https://blep.art/posts/125',
      ));
      expect(parsePublishedPostUrl('https://furaffinity.net/view/456789/'), (
        host: 'furaffinity.net',
        postId: 456789,
        url: 'https://www.furaffinity.net/view/456789',
      ));
      expect(parsePublishedPostUrl('https://www.furaffinity.net/view/10'), (
        host: 'furaffinity.net',
        postId: 10,
        url: 'https://www.furaffinity.net/view/10',
      ));
    });

    test('parsePublishedPostUrl rejects anything that is not a post', () {
      expect(
        parsePublishedPostUrl('https://derpibooru.org/images/abc'),
        isNull,
      );
      expect(parsePublishedPostUrl('https://derpibooru.org/images/'), isNull);
      expect(parsePublishedPostUrl('https://derpibooru.org/tags/1'), isNull);
      expect(parsePublishedPostUrl('https://e621.net/posts/'), isNull);
      expect(parsePublishedPostUrl('https://example.com/images/1'), isNull);
      expect(parsePublishedPostUrl('https://e621.net/images/1'), isNull);
      expect(parsePublishedPostUrl('https://derpibooru.org/posts/1'), isNull);
      expect(parsePublishedPostUrl(''), isNull);
      expect(parsePublishedPostUrl('not a url'), isNull);
      expect(parsePublishedPostUrl('ftp://e621.net/posts/1'), isNull);
    });

    test('manualPublishedUrl builds the canonical URL per host', () {
      expect(
        manualPublishedUrl(host: 'derpibooru.org', postId: 1),
        'https://derpibooru.org/images/1',
      );
      expect(
        manualPublishedUrl(host: 'https://www.tantabus.ai', postId: 2),
        'https://tantabus.ai/images/2',
      );
      expect(
        manualPublishedUrl(host: 'e621.net', postId: 3),
        'https://e621.net/posts/3',
      );
      expect(
        manualPublishedUrl(host: 'blep.art', postId: 4),
        'https://blep.art/posts/4',
      );
      expect(
        manualPublishedUrl(host: 'furaffinity.net', postId: 5),
        'https://www.furaffinity.net/view/5',
      );
      expect(
        manualPublishedUrl(host: 'example.com', postId: 6),
        'https://example.com/',
      );
    });

    test('isYouTubeUrl recognises watch, short and music links', () {
      expect(isYouTubeUrl('https://www.youtube.com/watch?v=abc123'), isTrue);
      expect(isYouTubeUrl('https://youtube.com/watch?v=abc123'), isTrue);
      expect(isYouTubeUrl('https://music.youtube.com/watch?v=abc123'), isTrue);
      expect(isYouTubeUrl('https://youtu.be/abc123'), isTrue);
      expect(isYouTubeUrl('https://www.youtube.com/shorts/abc123'), isTrue);
      expect(isYouTubeUrl('https://youtube.com/watch'), isFalse);
      expect(isYouTubeUrl('https://youtube.com/watch?x=1'), isFalse);
      expect(isYouTubeUrl('https://www.youtube.com/shorts/'), isFalse);
      expect(isYouTubeUrl('https://youtu.be/'), isFalse);
      expect(isYouTubeUrl('https://youtube.com/playlist?list=x'), isFalse);
      expect(isYouTubeUrl('https://vimeo.com/123'), isFalse);
      expect(isYouTubeUrl('https://example.com/watch?v=abc123'), isFalse);
      expect(isYouTubeUrl('not a url'), isFalse);
    });
  });

  group('StudioReference categories', () {
    test('work, tag and custom round-trip through the database row', () {
      final StudioReference workRef = StudioReference(
        title: 'Pose sheet',
        kind: StudioReferenceKind.file,
        path: '123_pose.png',
        workId: 7,
      );
      final StudioReference restoredWork = StudioReference.fromRow(
        workRef.toJson(),
      );
      expect(restoredWork.categoryType, StudioReferenceCategory.work);
      expect(restoredWork.categoryValue, isEmpty);
      expect(restoredWork.workId, 7);

      final StudioReference tagRef = StudioReference(
        title: 'Twilight refs',
        kind: StudioReferenceKind.url,
        path: 'https://example.com/twi.png',
        categoryType: StudioReferenceCategory.tag,
        categoryValue: 'twilight_sparkle',
      );
      final StudioReference restoredTag = StudioReference.fromRow(
        tagRef.toJson(),
      );
      expect(restoredTag.categoryType, StudioReferenceCategory.tag);
      expect(restoredTag.categoryValue, 'twilight_sparkle');
      expect(restoredTag.workId, isNull);

      final StudioReference customRef = StudioReference(
        title: 'Mood board',
        path: 'https://example.com/board',
        categoryType: StudioReferenceCategory.custom,
        categoryValue: 'Pose ideas',
      );
      final StudioReference restoredCustom = StudioReference.fromRow(
        customRef.toJson(),
      );
      expect(restoredCustom.categoryType, StudioReferenceCategory.custom);
      expect(restoredCustom.categoryValue, 'Pose ideas');
    });

    test('a legacy row without category columns defaults by work link', () {
      expect(
        StudioReference.fromRow({
          'title': 'Old linked',
          'work_id': 7,
        }).categoryType,
        StudioReferenceCategory.work,
      );
      expect(
        StudioReference.fromRow({'title': 'Old unlinked'}).categoryType,
        StudioReferenceCategory.custom,
      );
      expect(
        StudioReferenceCategory.fromName('nope'),
        StudioReferenceCategory.custom,
      );
    });

    test('video kind round-trips and is not a local file', () {
      final StudioReference video = StudioReference(
        title: 'Timelapse',
        kind: StudioReferenceKind.video,
        path: 'https://www.youtube.com/watch?v=abc123',
        categoryType: StudioReferenceCategory.custom,
        categoryValue: 'Process',
      );
      final StudioReference restored = StudioReference.fromRow(video.toJson());
      expect(restored.kind, StudioReferenceKind.video);
      expect(restored.isLocal, isFalse);
      expect(isYouTubeUrl(restored.path), isTrue);
    });
  });

  group('StudioWork published URLs', () {
    test('publishedUrls round-trips through the database row', () {
      final StudioWork work = StudioWork(
        title: 'W',
        publishedUrls: const [
          'https://derpibooru.org/images/1',
          'https://e621.net/posts/2',
        ],
      );
      final StudioWork restored = StudioWork.fromRow(work.toJson());
      expect(restored.publishedUrls, [
        'https://derpibooru.org/images/1',
        'https://e621.net/posts/2',
      ]);
      expect(StudioWork(title: 'Empty').publishedUrls, isEmpty);
      expect(StudioWork.fromRow({'title': 'Legacy'}).publishedUrls, isEmpty);
    });
  });

  group('UploadDraft', () {
    test('round-trips through the database row', () {
      final UploadDraft draft = UploadDraft(
        title: 'Twilight portrait',
        fileName: '123_twilight.png',
        tags: const ['twilight_sparkle', 'safe'],
        description: 'Lavender palette.',
        sources: const ['https://example.com/ref'],
        targetIds: const [1, 2],
        anonymous: true,
        faCategory: 'Artwork (Digital)',
        faTheme: 'All',
        faSpecies: 'Pony',
        faGender: 'Female',
        faScrap: true,
        faLockComments: true,
        faFolderIds: const ['10'],
        workId: 5,
        scheduledAt: DateTime(2026, 12, 10, 18),
      );
      final UploadDraft restored = UploadDraft.fromRow(draft.toJson());
      expect(restored.title, 'Twilight portrait');
      expect(restored.fileName, '123_twilight.png');
      expect(restored.tags, ['twilight_sparkle', 'safe']);
      expect(restored.rating, 'safe');
      expect(restored.description, 'Lavender palette.');
      expect(restored.sources, ['https://example.com/ref']);
      expect(restored.targetIds, [1, 2]);
      expect(restored.anonymous, isTrue);
      expect(restored.faCategory, 'Artwork (Digital)');
      expect(restored.faTheme, 'All');
      expect(restored.faSpecies, 'Pony');
      expect(restored.faGender, 'Female');
      expect(restored.faScrap, isTrue);
      expect(restored.faLockComments, isTrue);
      expect(restored.faFolderIds, ['10']);
      expect(restored.workId, 5);
      expect(restored.scheduledAt, DateTime(2026, 12, 10, 18));
      expect(restored.isScheduled, isTrue);
      expect(UploadDraft(title: 'Plain').isScheduled, isFalse);
      expect(UploadDraft(title: 'Plain').scheduledAt, isNull);
    });

    test('StudioWorkLink round-trips through the database row', () {
      final StudioWorkLink link = StudioWorkLink(
        workId: 3,
        host: 'derpibooru.org',
        postId: 3942193,
        url: 'https://derpibooru.org/images/3942193',
        title: 'Twilight portrait',
        kind: PublishedWorkKind.commission,
      );
      final StudioWorkLink restored = StudioWorkLink.fromRow(link.toJson());
      expect(restored.workId, 3);
      expect(restored.host, 'derpibooru.org');
      expect(restored.postId, 3942193);
      expect(restored.url, 'https://derpibooru.org/images/3942193');
      expect(restored.title, 'Twilight portrait');
      expect(restored.kind, PublishedWorkKind.commission);
    });
  });

  group('StudioRepository round 22', () {
    late AppDatabase sqlite;
    late StudioRepository repository;
    late Directory supportDir;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      supportDir = await Directory.systemTemp.createTemp('round22');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (MethodCall call) async {
              if (call.method == 'getApplicationSupportDirectory') {
                return supportDir.path;
              }
              return null;
            },
          );
    });

    setUp(() {
      sqlite = AppDatabase(NativeDatabase.memory());
      repository = StudioRepository(database: sqlite);
    });

    tearDown(() async {
      await sqlite.close();
    });

    tearDownAll(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
      await supportDir.delete(recursive: true);
    });

    test('manual: insert, get, update, delete, filter by kind', () async {
      final int tradeId = await repository.insertManualPublished(
        ManualPublishedWork(
          host: 'e621.net',
          postId: 42,
          kind: PublishedWorkKind.artTrade,
          title: 'Trade with Luna',
          url: 'https://e621.net/posts/42',
        ),
      );
      final int artId = await repository.insertManualPublished(
        ManualPublishedWork(
          host: 'derpibooru.org',
          postId: 1,
          title: 'Sketch',
          url: 'https://derpibooru.org/images/1',
        ),
      );
      expect(
        (await repository.getManualPublished(tradeId))?.kind,
        PublishedWorkKind.artTrade,
      );
      expect(
        (await repository.allManualPublished(
          kind: PublishedWorkKind.artTrade,
        )).length,
        1,
      );
      expect(
        (await repository.allManualPublished(
          kind: PublishedWorkKind.artwork,
        )).length,
        1,
      );
      expect((await repository.allManualPublished()).length, 2);

      await repository.updateManualPublished(
        (await repository.getManualPublished(
          tradeId,
        ))!.copyWith(title: 'Trade with Luna (done)'),
      );
      expect(
        (await repository.getManualPublished(tradeId))?.title,
        'Trade with Luna (done)',
      );

      await repository.deleteManualPublished(artId);
      expect(await repository.getManualPublished(artId), isNull);
      expect((await repository.allManualPublished()).length, 1);
    });

    test('manual: deleting an entry deletes its local file', () async {
      final File source = File('${supportDir.path}/sketch.png');
      await source.writeAsBytes([1, 2, 3]);
      final String stored = await repository.storeLocalManualFile(
        source,
        'sketch.png',
      );
      expect(await repository.localManualFile(stored), isNotNull);
      final int id = await repository.insertManualPublished(
        ManualPublishedWork(title: 'Local sketch', localFile: stored),
      );
      await repository.deleteManualPublished(id);
      expect(await repository.getManualPublished(id), isNull);
      expect(await repository.localManualFile(stored), isNull);
    });

    test('drafts: insert, get, update, delete', () async {
      final int id = await repository.insertDraft(
        UploadDraft(
          title: 'Twilight portrait',
          tags: const ['twilight_sparkle'],
          targetIds: const [1],
          faCategory: 'Artwork (Digital)',
        ),
      );
      final UploadDraft? got = await repository.getDraft(id);
      expect(got?.title, 'Twilight portrait');
      expect(got?.tags, ['twilight_sparkle']);
      expect(got?.targetIds, [1]);
      expect(got?.faCategory, 'Artwork (Digital)');
      expect(got?.scheduledAt, isNull);

      await repository.updateDraft(
        got!.copyWith(title: 'Twilight portrait v2', rating: 'suggestive'),
      );
      expect((await repository.getDraft(id))?.title, 'Twilight portrait v2');
      expect((await repository.getDraft(id))?.rating, 'suggestive');

      await repository.deleteDraft(id);
      expect(await repository.getDraft(id), isNull);
      expect(await repository.allDrafts(), isEmpty);
    });

    test('drafts: dueDrafts returns only due ones, oldest first', () async {
      final DateTime now = DateTime.now();
      await repository.insertDraft(
        UploadDraft(
          title: 'Future',
          scheduledAt: now.add(const Duration(hours: 1)),
        ),
      );
      await repository.insertDraft(UploadDraft(title: 'Plain'));
      final int laterId = await repository.insertDraft(
        UploadDraft(
          title: 'Due later',
          scheduledAt: now.subtract(const Duration(hours: 1)),
        ),
      );
      final int earlierId = await repository.insertDraft(
        UploadDraft(
          title: 'Due earlier',
          scheduledAt: now.subtract(const Duration(hours: 2)),
        ),
      );
      final List<UploadDraft> due = await repository.dueDrafts();
      expect(due.map((draft) => draft.id), [earlierId, laterId]);
      expect(due.map((draft) => draft.title), ['Due earlier', 'Due later']);
      expect((await repository.allDrafts()).length, 4);
    });

    test('drafts: deleting a draft deletes its local file', () async {
      final File source = File('${supportDir.path}/draft.png');
      await source.writeAsBytes([4, 5, 6]);
      final String stored = await repository.storeLocalDraftFile(
        source,
        'draft.png',
      );
      expect(await repository.localDraftFile(stored), isNotNull);
      final int id = await repository.insertDraft(
        UploadDraft(title: 'Draft with file', fileName: stored),
      );
      await repository.deleteDraft(id);
      expect(await repository.localDraftFile(stored), isNull);
    });

    test('work links: insert, list, delete', () async {
      final int workId = await repository.insertWork(StudioWork(title: 'W'));
      final int linkId = await repository.insertWorkLink(
        StudioWorkLink(
          workId: workId,
          host: 'derpibooru.org',
          postId: 1,
          url: 'https://derpibooru.org/images/1',
          title: 'Published there',
          kind: PublishedWorkKind.commission,
        ),
      );
      await repository.insertWorkLink(
        StudioWorkLink(
          workId: workId,
          host: 'e621.net',
          postId: 2,
          url: 'https://e621.net/posts/2',
          title: 'And there',
        ),
      );
      expect((await repository.allWorkLinks(workId)).length, 2);
      await repository.deleteWorkLink(linkId);
      final List<StudioWorkLink> remaining = await repository.allWorkLinks(
        workId,
      );
      expect(remaining.length, 1);
      expect(remaining.single.host, 'e621.net');
    });

    test('deleteWork deletes links but only unlinks drafts', () async {
      final int workId = await repository.insertWork(StudioWork(title: 'W'));
      await repository.insertWorkLink(
        StudioWorkLink(
          workId: workId,
          host: 'derpibooru.org',
          postId: 1,
          url: 'https://derpibooru.org/images/1',
          title: 'Published there',
        ),
      );
      final int draftId = await repository.insertDraft(
        UploadDraft(title: 'Upload in progress', workId: workId),
      );
      await repository.deleteWork(workId);
      expect(await repository.allWorkLinks(workId), isEmpty);
      final UploadDraft? draft = await repository.getDraft(draftId);
      expect(draft, isNotNull);
      expect(draft!.workId, isNull);
      expect(draft.title, 'Upload in progress');
    });

    test('references: category and video kind persist', () async {
      final int id = await repository.insertReference(
        StudioReference(
          title: 'Timelapse',
          kind: StudioReferenceKind.video,
          path: 'https://www.youtube.com/watch?v=abc123',
          categoryType: StudioReferenceCategory.tag,
          categoryValue: 'twilight_sparkle',
        ),
      );
      final StudioReference? got = await repository.getReference(id);
      expect(got?.kind, StudioReferenceKind.video);
      expect(got?.categoryType, StudioReferenceCategory.tag);
      expect(got?.categoryValue, 'twilight_sparkle');
      expect(got?.workId, isNull);
    });

    test(
      'works: publishedUrls persist and markWorkPublished appends',
      () async {
        final int id = await repository.insertWork(
          StudioWork(
            title: 'W',
            publishedUrls: const ['https://derpibooru.org/images/1'],
          ),
        );
        expect((await repository.getWork(id))?.publishedUrls, [
          'https://derpibooru.org/images/1',
        ]);
        expect(
          (await repository.getWork(id))?.status,
          StudioWorkStatus.pending,
        );

        await repository.markWorkPublished(
          (await repository.getWork(id))!,
          'https://e621.net/posts/2',
        );
        final StudioWork published = (await repository.getWork(id))!;
        expect(published.status, StudioWorkStatus.published);
        expect(published.publishedUrls, [
          'https://derpibooru.org/images/1',
          'https://e621.net/posts/2',
        ]);

        // Marking the same URL again does not duplicate it.
        await repository.markWorkPublished(
          published,
          'https://e621.net/posts/2',
        );
        final StudioWork again = (await repository.getWork(id))!;
        expect(again.publishedUrls, [
          'https://derpibooru.org/images/1',
          'https://e621.net/posts/2',
        ]);

        await repository.setWorkPublishedUrls(again, ['https://x.example/9']);
        expect((await repository.getWork(id))?.publishedUrls, [
          'https://x.example/9',
        ]);
      },
    );

    test('round 22 writes are logged with the new sections', () async {
      await repository.insertManualPublished(
        ManualPublishedWork(title: 'Logged manual'),
      );
      await repository.insertDraft(UploadDraft(title: 'Logged draft'));
      final int workId = await repository.insertWork(StudioWork(title: 'W'));
      await repository.insertWorkLink(
        StudioWorkLink(
          workId: workId,
          url: 'https://derpibooru.org/images/1',
          title: 'Logged link',
        ),
      );
      final List<StudioActivity> activity = await repository.allActivity();
      expect(
        activity.map((entry) => entry.section),
        containsAll(['manual', 'draft', 'work-link']),
      );
    });
  });

  group('schema v12 migration', () {
    test('a fresh in-memory database has the round 22 tables', () async {
      final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
      addTearDown(sqlite.close);
      final List<QueryRow> tables = await sqlite
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND "
            "name LIKE 'studio_%'",
          )
          .get();
      final Set<String> names = tables
          .map((row) => row.read<String>('name'))
          .toSet();
      expect(
        names,
        containsAll([
          'studio_manual_published_table',
          'studio_drafts_table',
          'studio_work_links_table',
        ]),
      );
      final List<QueryRow> refColumns = await sqlite
          .customSelect('PRAGMA table_info(studio_references_table)')
          .get();
      expect(
        refColumns.map((row) => row.read<String>('name')),
        containsAll(['category_type', 'category_value']),
      );
      final List<QueryRow> workColumns = await sqlite
          .customSelect('PRAGMA table_info(studio_works_table)')
          .get();
      expect(
        workColumns.map((row) => row.read<String>('name')),
        contains('published_urls'),
      );
    });

    test('the v12 SQL upgrades a v11-shaped database', () async {
      // A database built from the v11 SQL only, then upgraded with
      // the v12 SQL — the same statements onUpgrade runs for
      // `from < 12`.
      final QueryExecutor executor = NativeDatabase.memory();
      addTearDown(executor.close);
      await executor.ensureOpen(_MigrationTestUser());
      await executor.runCustom(studioTablesSql);
      await executor.runCustom(studioTablesV12Sql);
      final List<Map<String, Object?>> tables = await executor.runSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND "
        "name LIKE 'studio_%'",
        [],
      );
      final Set<String> names = tables
          .map((row) => row['name'].toString())
          .toSet();
      expect(
        names,
        containsAll([
          'studio_manual_published_table',
          'studio_drafts_table',
          'studio_work_links_table',
        ]),
      );
      final List<Map<String, Object?>> refColumns = await executor.runSelect(
        'PRAGMA table_info(studio_references_table)',
        [],
      );
      expect(
        refColumns.map((row) => row['name']),
        containsAll(['category_type', 'category_value']),
      );
      final List<Map<String, Object?>> workColumns = await executor.runSelect(
        'PRAGMA table_info(studio_works_table)',
        [],
      );
      expect(workColumns.map((row) => row['name']), contains('published_urls'));
      // And the new tables accept rows (the ALTERs did not break
      // the v11 tables either).
      await executor.runCustom(
        'INSERT INTO studio_manual_published_table '
        '(host, kind, title, url, created_at) '
        "VALUES ('e621.net', 'artTrade', 'T', "
        "'https://e621.net/posts/1', '2026-12-03T00:00:00.000')",
      );
      final List<Map<String, Object?>> rows = await executor.runSelect(
        'SELECT COUNT(*) AS n FROM studio_manual_published_table',
        [],
      );
      expect(rows.single['n'], 1);
    });
  });
}
