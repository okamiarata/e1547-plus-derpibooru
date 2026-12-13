import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

/// Round 22 published-works UI: the pure logic behind
/// PublishedWorksPage — the per-host uploader search tag (the e621
/// `user:` fix), the source-eligibility check, the filter logic
/// including Art Trades, the badge icons, the manual title
/// fallback, and the URL-parse → manual-insert flow. Widget
/// rendering itself still needs a real device (see PHILOMENA.md,
/// "What Okami must test").
void main() {
  group('publishedWorksSearchTags', () {
    test('e621-family hosts search by user:, the rest by uploader:', () {
      expect(
        publishedWorksSearchTags(host: 'e621.net', username: 'okamiarata'),
        'user:okamiarata order:id_desc',
      );
      expect(
        publishedWorksSearchTags(host: 'e926.net', username: 'okamiarata'),
        'user:okamiarata order:id_desc',
      );
      expect(
        publishedWorksSearchTags(host: 'blep.art', username: 'okamiarata'),
        'user:okamiarata order:id_desc',
      );
      expect(
        publishedWorksSearchTags(
          host: 'https://e621.net',
          username: 'okamiarata',
        ),
        'user:okamiarata order:id_desc',
      );
      expect(
        publishedWorksSearchTags(
          host: 'derpibooru.org',
          username: 'okamiarata',
        ),
        'uploader:okamiarata',
      );
      expect(
        publishedWorksSearchTags(
          host: 'furaffinity.net',
          username: 'okamiarata',
        ),
        'uploader:okamiarata',
      );
    });
  });

  group('isPublishedWorksHost', () {
    test('Philomena, Danbooru family and FurAffinity are sources', () {
      expect(isPublishedWorksHost('derpibooru.org'), isTrue);
      expect(isPublishedWorksHost('https://tantabus.ai'), isTrue);
      expect(isPublishedWorksHost('furbooru.org'), isTrue);
      expect(isPublishedWorksHost('e621.net'), isTrue);
      expect(isPublishedWorksHost('e926.net'), isTrue);
      expect(isPublishedWorksHost('blep.art'), isTrue);
      expect(isPublishedWorksHost('furaffinity.net'), isTrue);
    });

    test('anything else is skipped', () {
      expect(isPublishedWorksHost('example.com'), isFalse);
      expect(isPublishedWorksHost('danbooru.donmai.us'), isFalse);
      expect(isPublishedWorksHost(''), isFalse);
    });
  });

  group('PublishedWorkFilter', () {
    test('fromKind defaults each page to its own filter', () {
      expect(
        PublishedWorkFilter.fromKind(PublishedWorkKind.commission),
        PublishedWorkFilter.commission,
      );
      expect(
        PublishedWorkFilter.fromKind(PublishedWorkKind.artwork),
        PublishedWorkFilter.artwork,
      );
      expect(
        PublishedWorkFilter.fromKind(PublishedWorkKind.artTrade),
        PublishedWorkFilter.artTrade,
      );
    });

    test('matchesPost filters by mark, artTrade included', () {
      final Map<PublishedWorkKind?, PublishedWorkFilter> cases = {
        null: PublishedWorkFilter.uncategorized,
        PublishedWorkKind.commission: PublishedWorkFilter.commission,
        PublishedWorkKind.artwork: PublishedWorkFilter.artwork,
        PublishedWorkKind.artTrade: PublishedWorkFilter.artTrade,
      };
      for (final MapEntry<PublishedWorkKind?, PublishedWorkFilter> entry
          in cases.entries) {
        for (final PublishedWorkFilter filter in PublishedWorkFilter.values) {
          expect(
            filter.matchesPost(entry.key),
            filter == PublishedWorkFilter.all || filter == entry.value,
            reason: 'filter $filter on mark ${entry.key}',
          );
        }
      }
      // An art-trade mark is not an artwork.
      expect(
        PublishedWorkFilter.artwork.matchesPost(PublishedWorkKind.artTrade),
        isFalse,
      );
    });

    test('matchesManual never matches uncategorized', () {
      for (final PublishedWorkKind kind in PublishedWorkKind.values) {
        expect(PublishedWorkFilter.uncategorized.matchesManual(kind), isFalse);
        expect(PublishedWorkFilter.all.matchesManual(kind), isTrue);
        expect(PublishedWorkFilter.fromKind(kind).matchesManual(kind), isTrue);
      }
      expect(
        PublishedWorkFilter.artTrade.matchesManual(PublishedWorkKind.artwork),
        isFalse,
      );
    });

    test('manual entry dedupes its source post (§140)', () {
      final List<ManualPublishedWork> manual = [
        ManualPublishedWork(host: 'bsky.app', postId: 42, title: 'Chamito'),
      ];
      // Artworks page and All: the manual/folder item wins.
      expect(
        publishedManualDuplicatesSourcePost(
          manual: manual,
          host: 'bsky.app',
          postId: 42,
          kind: PublishedWorkKind.artwork,
        ),
        isTrue,
      );
      expect(
        publishedManualDuplicatesSourcePost(
          manual: manual,
          host: 'www.bsky.app',
          postId: 42,
          kind: null,
        ),
        isTrue,
      );
      // Another kind page / another post / another source: no.
      expect(
        publishedManualDuplicatesSourcePost(
          manual: manual,
          host: 'bsky.app',
          postId: 42,
          kind: PublishedWorkKind.commission,
        ),
        isFalse,
      );
      expect(
        publishedManualDuplicatesSourcePost(
          manual: manual,
          host: 'bsky.app',
          postId: 43,
          kind: null,
        ),
        isFalse,
      );
      expect(
        publishedManualDuplicatesSourcePost(
          manual: manual,
          host: 'e621.net',
          postId: 42,
          kind: null,
        ),
        isFalse,
      );
    });

    test('labels', () {
      expect(PublishedWorkFilter.all.label, 'All');
      expect(PublishedWorkFilter.commission.label, 'Commissions');
      expect(PublishedWorkFilter.artwork.label, 'Artworks');
      expect(PublishedWorkFilter.artTrade.label, 'Art Trades');
      expect(PublishedWorkFilter.uncategorized.label, 'Uncategorized');
      expect(PublishedWorkFilter.ych.label, 'YCH');
      expect(
        PublishedWorkFilter.fromKind(PublishedWorkKind.ych),
        PublishedWorkFilter.ych,
      );
    });
  });

  group('published section visibility (no uploads, §98)', () {
    bool visible({
      bool hasVisiblePosts = false,
      bool hasKnownUploads = false,
      bool isLoading = false,
      bool hasLoaded = true,
      Object? error,
    }) => publishedSectionVisible(
      hasVisiblePosts: hasVisiblePosts,
      hasKnownUploads: hasKnownUploads,
      isLoading: isLoading,
      hasLoaded: hasLoaded,
      error: error,
    );

    test('Artist Alley profile 404 hides the section silently', () {
      // Okami 2026-12-12: never uploaded to Artist Alley, so
      // Creator All showed a 404 section that should not exist.
      const Object error = CustomHostException(
        'Artist Alley could not find that post or artist (404).',
        statusCode: 404,
      );
      expect(publishedErrorMeansNoUploads(error), isTrue);
      expect(visible(error: error), isFalse);
      // Even with marks elsewhere, a gone profile has no
      // uploads to list.
      expect(visible(error: error, hasKnownUploads: true), isFalse);
    });

    test('empty loaded list and loading hide until uploads detected', () {
      expect(visible(), isFalse);
      expect(visible(isLoading: true, hasLoaded: false), isFalse);
      expect(
        visible(isLoading: true, hasLoaded: false, hasKnownUploads: true),
        isTrue,
      );
    });

    test('real failures show only for sources with known uploads', () {
      final Object network = DioException(
        requestOptions: RequestOptions(path: '/'),
        type: DioExceptionType.connectionError,
        message: 'Connection failed',
      );
      expect(publishedErrorMeansNoUploads(network), isFalse);
      expect(visible(error: network), isFalse);
      expect(visible(error: network, hasKnownUploads: true), isTrue);
      // An endpoint 404 is a real failure, not an empty profile.
      const Object endpoint = CustomHostException(
        'Api endpoint not found.',
        statusCode: 404,
      );
      expect(publishedErrorMeansNoUploads(endpoint), isFalse);
      expect(visible(error: endpoint), isFalse);
      expect(visible(error: endpoint, hasKnownUploads: true), isTrue);
    });

    test('kind pages count only posts marked for that section', () {
      final Map<int, PublishedWorkMark> artworkOnly = {
        1: PublishedWorkMark(
          host: 'artistalley.org',
          postId: 1,
          kind: PublishedWorkKind.artwork,
        ),
      };
      // Commissions: no commission-marked posts on this
      // source, so it must not appear there even though
      // uploads were detected and another section has marks.
      expect(
        publishedHasKnownUploads(
          filter: PublishedWorkFilter.commission,
          marks: artworkOnly,
          sawUploads: true,
        ),
        isFalse,
      );
      expect(
        publishedHasKnownUploads(
          filter: PublishedWorkFilter.artwork,
          marks: artworkOnly,
          sawUploads: false,
        ),
        isTrue,
      );
      expect(
        publishedHasKnownUploads(
          filter: PublishedWorkFilter.all,
          marks: const {},
          sawUploads: true,
        ),
        isTrue,
      );
      expect(
        publishedHasKnownUploads(
          filter: PublishedWorkFilter.all,
          marks: const {},
          sawUploads: false,
        ),
        isFalse,
      );
    });

    test('a source with uploads stays visible', () {
      expect(visible(hasVisiblePosts: true), isTrue);
      expect(
        visible(hasVisiblePosts: true, error: Exception('next page')),
        isTrue,
      );
    });
  });

  group('publishedWorkKindIcon', () {
    test('one distinct icon per kind, bookmark when unmarked', () {
      expect(publishedWorkKindIcon(null), Icons.bookmark_border);
      expect(
        publishedWorkKindIcon(PublishedWorkKind.commission),
        Icons.handshake,
      );
      expect(publishedWorkKindIcon(PublishedWorkKind.artwork), Icons.palette);
      expect(
        publishedWorkKindIcon(PublishedWorkKind.artTrade),
        Icons.swap_horiz,
      );
      expect(
        {
          publishedWorkKindIcon(null),
          publishedWorkKindIcon(PublishedWorkKind.commission),
          publishedWorkKindIcon(PublishedWorkKind.artwork),
          publishedWorkKindIcon(PublishedWorkKind.artTrade),
        }.length,
        4,
      );
    });
  });

  group('manual titles', () {
    test('fallback title names the post and host', () {
      expect(
        manualPublishedFallbackTitle(host: 'e621.net', postId: 42),
        'Post #42 on e621.net',
      );
    });

    test('first non-empty description line wins', () {
      expect(
        manualTitleFromDescription(
          '\n  Twilight portrait  \nsecond line',
          host: 'derpibooru.org',
          postId: 1,
        ),
        'Twilight portrait',
      );
      expect(
        manualTitleFromDescription(
          'Only line',
          host: 'derpibooru.org',
          postId: 1,
        ),
        'Only line',
      );
    });

    test('empty description falls back', () {
      expect(
        manualTitleFromDescription(
          '  \n\n ',
          host: 'furaffinity.net',
          postId: 5,
        ),
        'Post #5 on furaffinity.net',
      );
      expect(
        manualTitleFromDescription('', host: 'e621.net', postId: 3),
        'Post #3 on e621.net',
      );
    });

    test('long lines are cut to 80 characters', () {
      final String long = 'x' * 100;
      final String title = manualTitleFromDescription(
        long,
        host: 'e621.net',
        postId: 3,
      );
      expect(title.length, 80);
      expect(title.endsWith('…'), isTrue);
      final String exact = 'y' * 80;
      expect(
        manualTitleFromDescription(exact, host: 'e621.net', postId: 3),
        exact,
      );
    });
  });

  group('manual add by URL (parse → insert flow)', () {
    late AppDatabase sqlite;
    late StudioRepository repository;
    late Directory supportDir;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      supportDir = await Directory.systemTemp.createTemp('published-ui');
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

    test('an e621 URL becomes an art-trade manual entry', () async {
      final parsed = parsePublishedPostUrl('https://e621.net/posts/42');
      expect(parsed, isNotNull);
      final int id = await repository.insertManualPublished(
        ManualPublishedWork(
          host: parsed!.host,
          postId: parsed.postId,
          kind: PublishedWorkKind.artTrade,
          title: manualTitleFromDescription(
            'Trade with Luna',
            host: parsed.host,
            postId: parsed.postId!,
          ),
          url: parsed.url,
          thumbnailUrl: 'https://static1.e621.net/data/preview/42.jpg',
        ),
      );
      final ManualPublishedWork? got = await repository.getManualPublished(id);
      expect(got?.host, 'e621.net');
      expect(got?.postId, 42);
      expect(got?.kind, PublishedWorkKind.artTrade);
      expect(got?.title, 'Trade with Luna');
      expect(got?.url, 'https://e621.net/posts/42');
      expect(got?.thumbnailUrl, 'https://static1.e621.net/data/preview/42.jpg');
      expect(got?.isLocalFile, isFalse);
      expect(
        (await repository.allManualPublished(
          kind: PublishedWorkKind.artTrade,
        )).length,
        1,
      );
      // Re-categorize via the badge menu's update path.
      await repository.updateManualPublished(
        got!.copyWith(kind: PublishedWorkKind.artwork),
      );
      expect(
        (await repository.getManualPublished(id))?.kind,
        PublishedWorkKind.artwork,
      );
      expect(
        (await repository.allManualPublished(kind: PublishedWorkKind.artTrade)),
        isEmpty,
      );
    });

    test('an unresolvable post stores the fallback title', () async {
      final parsed = parsePublishedPostUrl(
        'https://derpibooru.org/images/3942193',
      );
      expect(parsed, isNotNull);
      final int id = await repository.insertManualPublished(
        ManualPublishedWork(
          host: parsed!.host,
          postId: parsed.postId,
          kind: PublishedWorkKind.commission,
          title: manualTitleFromDescription(
            '',
            host: parsed.host,
            postId: parsed.postId!,
          ),
          url: parsed.url,
        ),
      );
      final ManualPublishedWork? got = await repository.getManualPublished(id);
      expect(got?.title, 'Post #3942193 on derpibooru.org');
      expect(got?.thumbnailUrl, isNull);
    });

    test('a bad URL never reaches the repository', () async {
      expect(parsePublishedPostUrl('https://example.com/images/1'), isNull);
      expect(parsePublishedPostUrl('not a url'), isNull);
      expect((await repository.allManualPublished()), isEmpty);
    });
  });

  group('PublishedWorkFilter fanArt', () {
    test('fromKind defaults the Fan Arts page to its own filter', () {
      expect(
        PublishedWorkFilter.fromKind(PublishedWorkKind.fanArt),
        PublishedWorkFilter.fanArt,
      );
      expect(PublishedWorkFilter.fanArt.label, 'Fan Arts');
      expect(publishedWorkKindIcon(PublishedWorkKind.fanArt), Icons.favorite);
    });

    test('only fanArt marks and entries pass the fanArt filter', () {
      for (final PublishedWorkKind kind in PublishedWorkKind.values) {
        expect(
          PublishedWorkFilter.fanArt.matchesPost(kind),
          kind == PublishedWorkKind.fanArt,
        );
        expect(
          PublishedWorkFilter.fanArt.matchesManual(kind),
          kind == PublishedWorkKind.fanArt,
        );
      }
      expect(PublishedWorkFilter.fanArt.matchesPost(null), isFalse);
      expect(
        PublishedWorkFilter.all.matchesPost(PublishedWorkKind.fanArt),
        isTrue,
      );
      expect(
        PublishedWorkFilter.all.matchesManual(PublishedWorkKind.fanArt),
        isTrue,
      );
      expect(
        PublishedWorkFilter.uncategorized.matchesManual(
          PublishedWorkKind.fanArt,
        ),
        isFalse,
      );
      expect(
        PublishedWorkFilter.ych.matchesPost(PublishedWorkKind.ych),
        isTrue,
      );
      expect(
        PublishedWorkFilter.ych.matchesManual(PublishedWorkKind.ych),
        isTrue,
      );
      expect(
        PublishedWorkFilter.ych.matchesPost(PublishedWorkKind.fanArt),
        isFalse,
      );
      expect(PublishedWorkFilter.uncategorized.matchesPost(null), isTrue);
    });
  });

  /// The 2026-12-04 phone bugs, widget level: pick-a-file must
  /// store a bytes-only pick (Android content URIs, e.g. Google
  /// Photos) instead of silently dropping it, and tapping a
  /// manual post tile must open the gallery detail when the link
  /// resolves (browser fallback otherwise). No live reads: the
  /// picker is faked, link resolution answers from a fake Dio,
  /// the browser launch is recorded on the url_launcher channel.
  group('published sort and caption (§148)', () {
    Post post(int id, String title, DateTime date) =>
        samplePost(id: id).copyWith(description: title, createdAt: date);

    test('source posts sort by date newest first or name A–Z', () {
      final List<Post> posts = [
        post(1, 'chamito', DateTime.utc(2026, 1, 2)),
        post(2, 'Alebrije', DateTime.utc(2026, 1, 3)),
        post(3, 'beagle', DateTime.utc(2026, 1, 1)),
      ];
      expect(
        sortPublishedPosts(
          posts,
          PublishedSort.date,
          'bsky.app',
        ).map((p) => p.id),
        [2, 1, 3],
      );
      expect(
        sortPublishedPosts(
          posts,
          PublishedSort.name,
          'bsky.app',
        ).map((p) => p.id),
        [2, 3, 1],
      );
      expect(publishedPostTitle(posts.first, 'bsky.app'), 'chamito');
      expect(
        publishedPostTitle(samplePost(id: 9), 'bsky.app'),
        'Post #9 on bsky.app',
      );
    });

    test('manual works sort by upload date or name', () {
      final List<ManualPublishedWork> entries = [
        ManualPublishedWork(title: 'OwO', uploadDate: DateTime.utc(2026, 2, 1)),
        ManualPublishedWork(
          title: 'chamito',
          uploadDate: DateTime.utc(2026, 2, 3),
        ),
        ManualPublishedWork(
          title: 'Alebrije',
          createdAt: DateTime.utc(2026, 2, 2),
        ),
      ];
      expect(
        sortManualPublished(entries, PublishedSort.date).map((e) => e.title),
        ['chamito', 'Alebrije', 'OwO'],
      );
      expect(
        sortManualPublished(entries, PublishedSort.name).map((e) => e.title),
        ['Alebrije', 'chamito', 'OwO'],
      );
    });

    test('date label is yyyy-MM-dd, empty for epoch', () {
      expect(publishedDateLabel(DateTime(2026, 12, 5)), '2026-12-05');
      expect(
        publishedDateLabel(DateTime.fromMillisecondsSinceEpoch(0)),
        isEmpty,
      );
      expect(publishedDateLabel(null), isEmpty);
    });
  });

  group('manual dialog pick-a-file and tile tap (phone fixes)', () {
    late TestEnvironment env;
    late AppStorage storage;
    late StudioRepository repository;
    late IdentityClient identities;
    late RouterDrawerController drawerController;
    late Directory supportDir;

    setUpAll(() async {
      await initializeTestApp();
      env = await TestEnvironment.start();
      storage = AppStorage(
        preferences: await SharedPreferences.getInstance(),
        temporaryFiles: '.',
        queryCache: CachedQuery.asNewInstance(),
        sqlite: env.sqlite,
      );
      repository = StudioRepository(database: env.sqlite);
      identities = IdentityClient(database: env.sqlite);
      drawerController = RouterDrawerController(
        destinations: rootDestintations,
      );
      supportDir = await Directory.systemTemp.createTemp('published-phone');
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

    tearDownAll(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/url_launcher'),
            null,
          );
      identities.dispose();
      await env.dispose();
      await supportDir.delete(recursive: true);
    });

    setUp(() async {
      for (final ManualPublishedWork entry
          in await repository.allManualPublished()) {
        await repository.deleteManualPublished(entry.id!);
      }
    });

    Widget wrapPage({PublishedWorkKind? kind = PublishedWorkKind.commission}) =>
        env.app(
          PublishedWorksPage(kind: kind),
          providers: [
            ChangeNotifierProvider<RouterDrawerController>.value(
              value: drawerController,
            ),
            ChangeNotifierProvider<IdentityClient>.value(value: identities),
            Provider<AppStorage>.value(value: storage),
            // The sections build their own client per identity: point
            // it at the fake server while the identity keeps its
            // real host, so the section exists and searches the fake.
            Provider<ClientFactory>.value(
              value: _FakeHostClientFactory(env.fake.url),
            ),
          ],
        );

    Widget wrapTile(
      ManualPublishedWork entry, {
      PublicationLinkResolver? linkResolver,
    }) => env.app(
      Material(
        child: Center(
          child: SizedBox(
            width: 200,
            height: 200,
            child: ManualPublishedTile(
              entry: entry,
              repository: repository,
              linkResolver: linkResolver,
            ),
          ),
        ),
      ),
      providers: [
        ChangeNotifierProvider<RouterDrawerController>.value(
          value: drawerController,
        ),
        Provider<AppStorage>.value(value: storage),
      ],
    );

    /// The link resolver, answering the one Philomena link from a
    /// fake Dio (the same inline image as the references tests).
    PublicationLinkResolver fakeResolver() {
      final Dio dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.uri.toString() ==
                'https://derpibooru.org/api/v1/json/images/3942193') {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'image': {
                      'id': 3942193,
                      'width': 1200,
                      'height': 900,
                      'mime_type': 'image/png',
                      'format': 'png',
                      'tags': ['oc', 'safe'],
                      'representations': {
                        'full':
                            'https://derpicdn.net/img/view/2026/1/1/3942193__full.png',
                        'medium':
                            'https://derpicdn.net/img/view/2026/1/1/3942193__medium.png',
                        'thumb':
                            'https://derpicdn.net/img/view/2026/1/1/3942193__thumb.png',
                      },
                      'uploader': 'okamiarata',
                      'created_at': '2026-01-01T00:00:00Z',
                      'score': 42,
                      'faves': 10,
                      'comment_count': 3,
                    },
                  },
                ),
              );
              return;
            }
            handler.reject(
              DioException(
                requestOptions: options,
                response: Response(requestOptions: options, statusCode: 404),
                type: DioExceptionType.badResponse,
              ),
            );
          },
        ),
      );
      return PublicationLinkResolver(createDio: () => dio);
    }

    /// Waits until [isSettled] is true (or the rounds run out):
    /// the section clients are not the environment's client, so
    /// `env.settle` cannot see their requests, and the loading
    /// spinner may not be on screen yet when the wait starts —
    /// watching the spinner alone can break out before the
    /// query even begins.
    Future<void> settleSections(
      WidgetTester tester,
      bool Function() isSettled,
    ) async {
      await tester.runAsync(() async {
        for (int i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await Future<void>.delayed(const Duration(milliseconds: 100));
          if (isSettled()) break;
        }
      });
      await tester.pump();
    }

    Future<void> openAddDialog(WidgetTester tester) async {
      await tester.pumpWidget(wrapPage());
      await env.settle(tester, animating: true);
      await tester.tap(find.byTooltip('Add manually'));
      await env.settle(tester, animating: true);
      // The dialog title repeats the page button's label, so
      // assert the dialog by its own pick button instead.
      expect(find.text('Pick a file'), findsOneWidget);
    }

    /// Fills the metadata editor's required fields and saves:
    /// the pick / URL add only opens the editor (round 25), the
    /// entry is stored from here.
    Future<void> completeEditor(WidgetTester tester) async {
      // 'Add work' is both the editor's app-bar title and its
      // save button label.
      expect(find.text('Add work'), findsWidgets);
      for (final (String label, String text) in [
        ('Title *', 'Owo work'),
        ('Tags *', 'oc, safe'),
        ('Description *', 'A test work.'),
      ]) {
        final Finder field = find.widgetWithText(TextFormField, label);
        // ensureVisible only starts the scroll animation: settle
        // before typing, or the keystrokes land on the wrong
        // field.
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.enterText(field, text);
      }
      await tester.tap(find.byTooltip('Save'));
      await env.settle(tester, animating: true);
    }

    testWidgets('bytes-only pick stores the entry', (tester) async {
      final _FakeFilePicker picker = _FakeFilePicker([
        PlatformFile(
          name: 'owo.png',
          size: testPngBytes.length,
          bytes: testPngBytes,
        ),
      ]);
      FilePicker.platform = picker;

      await openAddDialog(tester);
      await tester.tap(find.text('Pick a file'));
      await env.settle(tester, animating: true);

      expect(picker.withDataRequested, isTrue);
      // The pick routes through the system Files UI (custom
      // type with the shared image extensions), not the Gallery
      // app's FileType.image path.
      expect(picker.typeRequested, FileType.custom);
      expect(picker.allowedExtensionsRequested, studioImagePickerExtensions);
      // The bytes store writes real files: env.settle only
      // tracks HTTP in-flight, not file I/O, so the editor
      // opens after settle's window closes. Wait for it with
      // the pump-until helper instead.
      await settleSections(
        tester,
        () => find.text('Add work').evaluate().isNotEmpty,
      );
      // The pick opens the metadata editor (round 25): the
      // entry is only stored once the required fields are filled
      // and saved there.
      await completeEditor(tester);
      // The editor saved and popped; the page is back.
      expect(find.text('Commissions'), findsOneWidget);
      // Repository + file reads at the end of the body run in
      // runAsync: with no pump after them, the fake async zone
      // never delivers their results.
      await tester.runAsync(() async {
        final List<ManualPublishedWork> manual = await repository
            .allManualPublished();
        expect(manual.length, 1);
        expect(manual.single.localFile, isNotNull);
        expect(manual.single.title, 'Owo work');
        expect(manual.single.tags, ['oc', 'safe']);
        expect(manual.single.description, 'A test work.');
        final File? stored = await repository.localManualFile(
          manual.single.localFile!,
        );
        expect(stored, isNotNull);
        expect(await stored!.readAsBytes(), testPngBytes);
      });
    });

    testWidgets('a pick with a path still stores the entry', (tester) async {
      final File real = File('${supportDir.path}/real.png');
      // Real file IO in a test body needs runAsync: without a
      // pump after it, the fake async zone never delivers it.
      await tester.runAsync(() => real.writeAsBytes(testPngBytes));
      final _FakeFilePicker picker = _FakeFilePicker([
        PlatformFile(
          name: 'real.png',
          size: testPngBytes.length,
          path: real.path,
        ),
      ]);
      FilePicker.platform = picker;

      await openAddDialog(tester);
      await tester.tap(find.text('Pick a file'));
      await env.settle(tester, animating: true);

      await completeEditor(tester);
      // Repository + file reads at the end of the body run in
      // runAsync: with no pump after them, the fake async zone
      // never delivers their results.
      await tester.runAsync(() async {
        final List<ManualPublishedWork> manual = await repository
            .allManualPublished();
        expect(manual.length, 1);
        final File? stored = await repository.localManualFile(
          manual.single.localFile!,
        );
        expect(stored, isNotNull);
        expect(await stored!.readAsBytes(), testPngBytes);
      });
    });

    testWidgets('a pick with neither path nor bytes shows an error', (
      tester,
    ) async {
      FilePicker.platform = _FakeFilePicker([
        PlatformFile(name: 'ghost.png', size: 0),
      ]);

      await openAddDialog(tester);
      await tester.tap(find.text('Pick a file'));
      await env.settle(tester, animating: true);

      // The dialog stays open with a visible error instead of
      // silently dropping the pick. (The dialog title repeats
      // the page button's label, so the open dialog is asserted
      // by its own pick button.)
      expect(find.text('Pick a file'), findsOneWidget);
      expect(find.textContaining('Could not save that file'), findsOneWidget);
      expect(
        await tester.runAsync(() => repository.allManualPublished()),
        isEmpty,
      );
    });

    testWidgets('a picker failure shows an error', (tester) async {
      final _FakeFilePicker picker = _FakeFilePicker([])
        ..errorToThrow = Exception('no app to handle the pick');
      FilePicker.platform = picker;

      await openAddDialog(tester);
      await tester.tap(find.text('Pick a file'));
      await env.settle(tester, animating: true);

      // The dialog stays open with a visible error instead of
      // silently dropping the failed pick.
      expect(find.text('Pick a file'), findsOneWidget);
      expect(find.textContaining('Could not pick a file:'), findsOneWidget);
      expect(picker.typeRequested, FileType.custom);
      expect(picker.allowedExtensionsRequested, studioImagePickerExtensions);
      expect(
        await tester.runAsync(() => repository.allManualPublished()),
        isEmpty,
      );
    });

    testWidgets('a direct image URL opens the editor', (tester) async {
      await openAddDialog(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Post URL'),
        'https://example.com/owo.png',
      );
      await tester.tap(find.text('Add'));
      await env.settle(tester, animating: true);

      // The URL is not a post link: the editor opens with the
      // URL as the entry's image, so its info can be added.
      await completeEditor(tester);
      expect(find.text('Commissions'), findsOneWidget);
      await tester.runAsync(() async {
        final List<ManualPublishedWork> manual = await repository
            .allManualPublished();
        expect(manual.length, 1);
        expect(manual.single.url, 'https://example.com/owo.png');
        expect(manual.single.thumbnailUrl, 'https://example.com/owo.png');
        expect(manual.single.host, 'example.com');
      });
    });

    testWidgets('a resolved tile opens the gallery detail', (tester) async {
      final ManualPublishedWork entry = ManualPublishedWork(
        host: 'derpibooru.org',
        postId: 3942193,
        kind: PublishedWorkKind.commission,
        title: 'Link owo',
        url: 'https://derpibooru.org/images/3942193',
        thumbnailUrl: 'https://example.com/thumb.jpg',
      );
      await tester.pumpWidget(wrapTile(entry, linkResolver: fakeResolver()));
      await env.settle(tester, animating: true);
      await tester.tap(find.text('Link owo'));
      await env.settle(tester, animating: true);

      expect(find.byType(PostDetail), findsOneWidget);
      // PostDetail schedules timers on dispose: tear the tree
      // down inside the test.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the tile shows a spinner while the link resolves', (
      tester,
    ) async {
      final Completer<void> release = Completer<void>();
      final Dio dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            await release.future;
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data:
                    jsonDecode(
                          '{"image": {"id": 3942193, "width": 1200, "height": 900,'
                          ' "mime_type": "image/png", "format": "png",'
                          ' "tags": ["oc", "safe"],'
                          ' "representations": {"full":'
                          ' "https://derpicdn.net/img/view/2026/1/1/3942193__full.png",'
                          ' "medium":'
                          ' "https://derpicdn.net/img/view/2026/1/1/3942193__medium.png",'
                          ' "thumb":'
                          ' "https://derpicdn.net/img/view/2026/1/1/3942193__thumb.png"},'
                          ' "uploader": "okamiarata",'
                          ' "created_at": "2026-01-01T00:00:00Z",'
                          ' "score": 42, "faves": 10, "comment_count": 3}}',
                        )
                        as Map<String, dynamic>,
              ),
            );
          },
        ),
      );
      final ManualPublishedWork entry = ManualPublishedWork(
        host: 'derpibooru.org',
        postId: 3942193,
        kind: PublishedWorkKind.commission,
        title: 'Link owo',
        url: 'https://derpibooru.org/images/3942193',
        thumbnailUrl: 'https://example.com/thumb.jpg',
      );
      await tester.pumpWidget(
        wrapTile(
          entry,
          linkResolver: PublicationLinkResolver(createDio: () => dio),
        ),
      );
      await env.settle(tester, animating: true);
      await tester.tap(find.text('Link owo'));
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      release.complete();
      await env.settle(tester, animating: true);
      expect(find.byType(PostDetail), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('an unresolvable tile falls back to the browser', (
      tester,
    ) async {
      final List<String> launched = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/url_launcher'),
            (MethodCall call) async {
              if (call.method == 'launch') {
                launched.add((call.arguments as Map)['url'] as String);
                return true;
              }
              return null;
            },
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/url_launcher'),
              null,
            ),
      );
      final ManualPublishedWork entry = ManualPublishedWork(
        host: 'example.com',
        kind: PublishedWorkKind.commission,
        title: 'Elsewhere owo',
        url: 'https://example.com/some-post',
        thumbnailUrl: 'https://example.com/thumb.jpg',
      );
      await tester.pumpWidget(wrapTile(entry));
      await env.settle(tester, animating: true);
      await tester.tap(find.text('Elsewhere owo'));
      await env.settle(tester, animating: true);

      expect(launched, ['https://example.com/some-post']);
      expect(find.byType(PostDetail), findsNothing);
    });

    testWidgets('a local-file tile opens the manual viewer', (tester) async {
      // Real file IO in a test body needs runAsync (see above).
      final String stored = (await tester.runAsync(
        () => repository.storeLocalManualFileBytes(testPngBytes, 'owo.png'),
      ))!;
      final ManualPublishedWork entry = ManualPublishedWork(
        kind: PublishedWorkKind.commission,
        title: 'Local owo',
        localFile: stored,
      );
      await tester.pumpWidget(wrapTile(entry));
      await env.settle(tester, animating: true);
      await tester.tap(find.text('Local owo'));
      await env.settle(tester, animating: true);

      // The manual-data viewer (round 25) renders the file in
      // its gallery-viewer shape, with edit + delete. (Both the
      // tile behind and the viewer carry Edit/Delete, so the
      // tooltips match more than once.)
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('Local owo'), findsWidgets);
      expect(find.byTooltip('Edit'), findsWidgets);
      expect(find.byTooltip('Delete'), findsWidgets);
    });

    /// Tears the page down inside the test: the sections leave a
    /// 5-minute CachedQuery delete timer behind on dispose, and
    /// the test fails on the pending timer if the tree is still
    /// mounted at teardown.
    Future<void> disposePage(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 5, seconds: 1));
    }

    testWidgets('§303 Creator section has the FAB + (Commissions)', (
      tester,
    ) async {
      await tester.pumpWidget(wrapPage());
      await env.settle(tester, animating: true);
      final Finder fab = find.byType(FloatingActionButton);
      expect(fab, findsOneWidget);
      expect(
        tester.widget<FloatingActionButton>(fab).tooltip,
        'Add to Commissions',
      );
      await tester.tap(fab);
      await tester.pumpAndSettle();
      // Same add dialog as the appbar +.
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await disposePage(tester);
    });

    testWidgets('a section with no uploads hides its header', (tester) async {
      await identities.add(
        const IdentityRequest(host: 'https://e621.net', username: 'okamiarata'),
      );
      // The fake server knows no 'okamiarata', so the uploader
      // search answers zero posts.
      await tester.pumpWidget(wrapPage());
      await env.settle(tester, animating: true);
      await settleSections(
        tester,
        () =>
            find.text('e621.net — okamiarata').evaluate().isEmpty ||
            find.text('Failed to load posts').evaluate().isNotEmpty,
      );

      expect(find.text('e621.net — okamiarata'), findsNothing);
      expect(find.text('No posts'), findsNothing);
      expect(find.text('Failed to load posts'), findsNothing);
      await disposePage(tester);
    });

    testWidgets('a section with uploads still shows its header', (
      tester,
    ) async {
      await identities.add(
        const IdentityRequest(host: 'https://e926.net', username: 'user_34'),
      );
      // The fake server's first fixture post belongs to no known
      // user: point it at user_34 (id 3044) and mark it a
      // commission so the Commissions page's filter keeps it.
      env.fake.state.posts[0]['uploader_id'] = 3044;
      await repository.setMark('e926.net', 1000, PublishedWorkKind.commission);
      await tester.pumpWidget(wrapPage());
      await env.settle(tester, animating: true);
      await settleSections(
        tester,
        () => find.byType(PostTile).evaluate().isNotEmpty,
      );

      expect(find.text('e926.net — user_34'), findsOneWidget);
      expect(find.byType(PostTile), findsOneWidget);
      await disposePage(tester);
    });

    testWidgets('source tile ⋮ below moves it to a folder (§148)', (
      tester,
    ) async {
      // A marked source upload (not a manual work): the ⋮
      // below, like Comics/manual, organizes it into a folder
      // of its section as itself, with no manual duplicate.
      final List<Identity> existing =
          await tester.runAsync(() => identities.all()) ?? <Identity>[];
      if (!existing.any((e) => e.username == 'user_34')) {
        await identities.add(
          const IdentityRequest(host: 'https://e926.net', username: 'user_34'),
        );
      }
      env.fake.state.posts[0]['uploader_id'] = 3044;
      await repository.setMark('e926.net', 1000, PublishedWorkKind.commission);
      const SectionFolder first = SectionFolder(
        id: 'commissions-source-first',
        section: 'commissions',
        title: 'Source first',
      );
      const SectionFolder target = SectionFolder(
        id: 'commissions-source-target',
        section: 'commissions',
        title: 'Source target',
      );
      final String itemId = publishedPostFolderItemId('e926.net', 1000);
      await tester.runAsync(() async {
        await SectionFoldersStore.add(first);
        await SectionFoldersStore.add(target);
        await SectionFoldersStore.assignItems(
          section: 'commissions',
          itemIds: [itemId, 'other-item'],
          folderId: first.id,
        );
      });
      addTearDown(() async {
        await SectionFoldersStore.remove(first.id);
        await SectionFoldersStore.remove(target.id);
      });

      await tester.pumpWidget(wrapPage());
      await env.settle(tester, animating: true);
      await settleSections(
        tester,
        () => find.byTooltip('Organize item').evaluate().isNotEmpty,
      );
      // §158: Sort is a top-bar dropdown like the reading
      // button; the medium categories are the segmented row.
      expect(find.byTooltip('Sort'), findsOneWidget);
      expect(find.text('All media'), findsOneWidget);
      expect(find.text('Sort: Date'), findsNothing);
      await tester.tap(find.byTooltip('Sort'));
      await env.settle(tester, animating: true);
      expect(find.text('Sort: Date'), findsOneWidget);
      await tester.tap(find.text('Sort: Name'));
      await env.settle(tester, animating: true);
      await tester.scrollUntilVisible(
        find.byTooltip('Organize item').first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await env.settle(tester, animating: true);
      // Caption below like a manual work: name, source, date.
      expect(find.textContaining('e926.net · '), findsWidgets);
      // §154: source tile ⋮ below, visibly white like Comics.
      final Icon sourceOrganizeIcon = tester.widget<Icon>(
        find
            .descendant(
              of: find.byTooltip('Organize item').first,
              matching: find.byIcon(Icons.more_vert),
            )
            .first,
      );
      expect(sourceOrganizeIcon.color, Colors.white);
      await tester.scrollUntilVisible(
        find.byTooltip('Organize item').first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await env.settle(tester, animating: true);
      await tester.tap(find.byTooltip('Organize item').first);
      await env.settle(tester, animating: true);
      expect(find.text('Creator details / category'), findsOneWidget);
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Move up'), findsOneWidget);
      expect(find.text('Move down'), findsOneWidget);
      expect(find.text('Move to…'), findsOneWidget);
      expect(find.text('Remove from folder'), findsOneWidget);

      // Rename is local only (§148): caption and stored
      // override change, the source post does not.
      await tester.tap(find.text('Rename'));
      await env.settle(tester, animating: true);
      await tester.enterText(find.byType(TextField), 'Chamito renamed');
      await tester.tap(find.text('Save'));
      await settleSections(
        tester,
        () =>
            find.text('Chamito renamed').evaluate().isNotEmpty &&
            find.byTooltip('Organize item').evaluate().isNotEmpty &&
            find.byType(AlertDialog).evaluate().isEmpty,
      );
      expect(find.text('Chamito renamed'), findsOneWidget);
      await tester.runAsync(() async {
        expect(await repository.allPublishedTitles('e926.net'), {
          1000: 'Chamito renamed',
        });
      });
      await tester.scrollUntilVisible(
        find.byTooltip('Organize item').first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await env.settle(tester, animating: true);
      await tester.tap(find.byTooltip('Organize item').first);
      await env.settle(tester, animating: true);

      // Creator details / category opens the badge menu.
      await tester.tap(find.text('Creator details / category'));
      await env.settle(tester, animating: true);
      expect(find.text('Uncategorized'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await env.settle(tester, animating: true);

      await tester.tap(find.byTooltip('Organize item').first);
      await env.settle(tester, animating: true);
      await tester.tap(find.text('Move down'));
      await env.settle(tester, animating: true);
      await tester.runAsync(() async {
        expect((await SectionFoldersStore.byId(first.id))?.itemIds, [
          'other-item',
          itemId,
        ]);
      });

      await tester.tap(find.byTooltip('Organize item').first);
      await env.settle(tester, animating: true);
      await tester.tap(find.text('Move to…'));
      await env.settle(tester, animating: true);
      await tester.tap(find.text('Source target').last);
      await env.settle(tester, animating: true);
      await tester.runAsync(() async {
        expect((await SectionFoldersStore.byId(target.id))?.itemIds, [itemId]);
        expect((await SectionFoldersStore.byId(first.id))?.itemIds, [
          'other-item',
        ]);
        // No manual duplicate was created for the source post.
        expect(
          (await repository.allManualPublished()).where(
            (entry) => entry.postId == 1000,
          ),
          isEmpty,
        );
      });

      await tester.tap(find.byTooltip('Organize item').first);
      await env.settle(tester, animating: true);
      await tester.tap(find.text('Remove from folder'));
      await env.settle(tester, animating: true);
      await tester.runAsync(() async {
        expect((await SectionFoldersStore.byId(target.id))?.itemIds, isEmpty);
      });
      await repository.setPublishedTitle('e926.net', 1000, null);
      await disposePage(tester);
    });

    testWidgets('All shows profile uploads labelled Unmarked', (tester) async {
      // Okami 2026-12-12: All = every section's works plus
      // Gallery profile uploads; unassigned say Unmarked.
      final List<Identity> existing =
          await tester.runAsync(() => identities.all()) ?? <Identity>[];
      if (!existing.any((e) => e.username == 'user_34')) {
        await identities.add(
          const IdentityRequest(host: 'https://e926.net', username: 'user_34'),
        );
      }
      env.fake.state.posts[0]['uploader_id'] = 3044;
      await repository.clearMark('e926.net', 1000);
      await tester.pumpWidget(wrapPage(kind: null));
      await env.settle(tester, animating: true);
      await settleSections(
        tester,
        () => find.text('Unmarked').evaluate().isNotEmpty,
      );
      expect(find.text('All'), findsWidgets);
      expect(find.byType(PostTile), findsWidgets);
      expect(find.text('Unmarked'), findsOneWidget);
      await disposePage(tester);
      // Restore the shared fixture mark for later tests.
      await repository.setMark('e926.net', 1000, PublishedWorkKind.commission);
    });

    testWidgets('manual works list above the source sections', (tester) async {
      // A source section with uploads: reuse the e926/user_34
      // identity when an earlier test already added it, else
      // set it up here (fixture post 1000 belongs to user_34,
      // marked a commission so the Commissions page keeps it).
      // all() is a watch().future: awaited in the fake-async
      // body it completes but leaves Drift's stream scheduling
      // pending in the zone, and the test never ends — read it
      // in runAsync instead.
      final List<Identity> existing =
          await tester.runAsync(() => identities.all()) ?? <Identity>[];
      final bool hasSource = existing.any(
        (identity) =>
            identity.username == 'user_34' &&
            identity.host.contains('e926.net'),
      );
      if (!hasSource) {
        await identities.add(
          const IdentityRequest(host: 'https://e926.net', username: 'user_34'),
        );
        env.fake.state.posts[0]['uploader_id'] = 3044;
        await repository.setMark(
          'e926.net',
          1000,
          PublishedWorkKind.commission,
        );
      }
      await repository.insertManualPublished(
        ManualPublishedWork(
          kind: PublishedWorkKind.commission,
          title: 'Manual owo',
          url: 'https://example.com/manual',
        ),
      );
      await tester.pumpWidget(wrapPage());
      await env.settle(tester, animating: true);
      await settleSections(
        tester,
        () =>
            find.byType(PostTile).evaluate().isNotEmpty &&
            find.text('Manual (1)').evaluate().isNotEmpty,
      );

      expect(find.text('Manual (1)'), findsOneWidget);
      final Offset manualTop = tester.getTopLeft(find.text('Manual (1)'));
      // The folders strip (§139) pushes the source header
      // below the fold; scroll it into view before measuring.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
      await env.settle(tester, animating: true);
      expect(find.text('e926.net — user_34'), findsOneWidget);
      final Offset sourceTop = tester.getTopLeft(
        find.text('e926.net — user_34'),
      );
      expect(manualTop.dy, lessThan(sourceTop.dy + 600));
      await disposePage(tester);
    });
  });
}

/// A 1x1 PNG, the bytes a bytes-only pick from Android would
/// carry (same image as the references tests store).
final Uint8List testPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4'
  'z9DwHwAGAAJ/IQJzOwAAAABJRU5ErkJggg==',
);

/// A [FilePicker] that returns a fixed list of files, recording
/// whether the caller asked for the bytes (withData) — the bit
/// that matters on Android content URIs.
class _FakeFilePicker extends FilePicker {
  _FakeFilePicker(this.files);

  final List<PlatformFile> files;

  bool? withDataRequested;

  /// The pick type and extensions the caller asked for, and an
  /// optional error the pick throws — the studio pickers must
  /// ask for the custom image type (system Files UI), not
  /// [FileType.image] (Gallery app), and a failure must surface.
  FileType? typeRequested;

  List<String>? allowedExtensionsRequested;

  Exception? errorToThrow;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    withDataRequested = withData;
    typeRequested = type;
    allowedExtensionsRequested = allowedExtensions;
    if (errorToThrow != null) throw errorToThrow!;
    return FilePickerResult(files);
  }
}

/// A [ClientFactory] that builds section clients against the
/// fake server instead of the identity's real host, so a section
/// can run its uploader search without live reads — the identity
/// keeps its real host, so the section still exists and its
/// header still names that host.
class _FakeHostClientFactory extends ClientFactory {
  _FakeHostClientFactory(this.fakeUrl);

  final String fakeUrl;

  @override
  Client create(ClientConfig config) => Client(
    identity: config.identity.copyWith(host: fakeUrl),
    traits: config.traits,
    storage: config.storage,
    onHeadersChanged: config.onHeadersChanged,
  );
}
