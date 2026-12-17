import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/data/manual_published.dart';
import 'package:e1547/studio/data/published.dart';
import 'package:e1547/studio/data/reference.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/widget/section_folders.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

/// The post detail quick-save "+": a local-only button above the
/// heart that files the post into References or one of the
/// published-works kinds, or copies its link — without the user
/// copying anything by hand.
void main() {
  setUpAll(initializeTestApp);

  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;

  /// The last text the app copied to the clipboard, captured by
  /// the platform-channel mock below. The test binding has no
  /// engine clipboard, so `Clipboard.getData` never answers — the
  /// mock records `Clipboard.setData` and answers `getData` from
  /// it instead.
  String? copiedText;

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (
          MethodCall call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            copiedText =
                (call.arguments as Map<String, dynamic>)['text'] as String?;
            return null;
          }
          if (call.method == 'Clipboard.getData') {
            final String? text = copiedText;
            return text == null ? null : <String, dynamic>{'text': text};
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    copiedText = null;
  });

  // The env starts in setUp, like the other widget tests: starting
  // it inside a test body leaves the fake server's idle timer
  // pending at the end of the body, and the test framework fails
  // the test for it (the invariant check runs before tearDown).
  Future<void> start({required bool loggedIn}) async {
    env = await TestEnvironment.start(
      credentials: loggedIn
          ? const Credentials(username: 'tester', password: 'key')
          : null,
    );
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    repository = StudioRepository(database: env.sqlite);
  }

  Post testPost() => samplePost(
    id: 42,
    preview: 'https://example.com/preview.jpg',
  ).copyWith(description: 'A test post\nsecond line');

  String expectedUrl(Post post) =>
      postPageUrl(post: post, host: env.client.identity.host);

  String expectedHost() => Uri.parse(env.client.identity.host).host;

  Future<void> pumpActions(WidgetTester tester, Post post) async {
    await tester.pumpWidget(
      env.app(
        Scaffold(body: PostDetailActions(post: post)),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await tester.pump();
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.add));
    // Bounded pumps, not pumpAndSettle: the skeleton shimmer in
    // the test app never settles, so pumpAndSettle would hang.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await env.settle(tester);
  }

  /// Lets the 1s confirmation snackbar run out, so its text
  /// cannot collide with the next menu's item labels.
  Future<void> dismissSnackbars(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 2));
  }

  group('PostDetailActions', () {
    setUp(() async => start(loggedIn: true));

    tearDown(() => env.dispose());

    displayTest('logged in: "+" renders above the heart', (tester) async {
      final Post post = testPost();
      await pumpActions(tester, post);

      expect(find.byIcon(Icons.add), findsOneWidget);
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      expect(
        tester.getCenter(find.byIcon(Icons.add)).dy,
        lessThan(tester.getCenter(find.byIcon(Icons.favorite)).dy),
      );
    });

    displayTest('§616 synthetic Downloads/Multimedia: no empty like circle', (
      tester,
    ) async {
      await tester.pumpWidget(
        env.app(
          Scaffold(
            body: MultimediaDetailScope(
              synthetic: true,
              child: PostDetailActions(post: testPost()),
            ),
          ),
          providers: [Provider<AppStorage>.value(value: storage)],
        ),
      );
      await tester.pump();
      expect(find.byIcon(Icons.favorite), findsNothing);
      expect(find.byIcon(Icons.add), findsOneWidget);
      // Only + and bookmark FABs, reflowed with no gap circle.
      expect(find.byType(FloatingActionButton), findsNWidgets(2));
    });

    displayTest('tapping "+" expands the quick-save actions', (tester) async {
      await pumpActions(tester, testPost());
      await openMenu(tester);

      expect(find.text('Save to References'), findsOneWidget);
      expect(find.text('Save as YCH'), findsOneWidget);
      expect(find.text('Save as Art Trade'), findsOneWidget);
      expect(find.text('Save as Commission'), findsOneWidget);
      expect(find.text('Save as Artwork'), findsOneWidget);
      expect(find.text('Save as Fan Art'), findsOneWidget);
      expect(find.text('Copy link'), findsOneWidget);
    });

    displayTest('Save to References inserts exactly one row', (tester) async {
      final Post post = testPost();
      await pumpActions(tester, post);
      await openMenu(tester);
      await choose(tester, 'Save to References');

      expect(find.text('Saved to References'), findsOneWidget);
      final List<StudioReference> rows = await repository.allReferences();
      expect(rows, hasLength(1));
      expect(rows.single.kind, StudioReferenceKind.link);
      expect(rows.single.path, expectedUrl(post));
      expect(rows.single.title, 'A test post');
    });

    displayTest('Save to References twice reports already-saved', (
      tester,
    ) async {
      final Post post = testPost();
      await pumpActions(tester, post);

      await openMenu(tester);
      await choose(tester, 'Save to References');
      await dismissSnackbars(tester);

      await openMenu(tester);
      await choose(tester, 'Save to References');

      expect(find.text('Already in References'), findsOneWidget);
      expect(await repository.allReferences(), hasLength(1));
    });

    displayTest('Save as YCH inserts a manual work of that kind', (
      tester,
    ) async {
      final Post post = testPost();
      await pumpActions(tester, post);
      await openMenu(tester);
      await choose(tester, 'Save as YCH');

      expect(find.text('Saved as YCH'), findsOneWidget);
      final List<ManualPublishedWork> rows = await repository
          .allManualPublished(kind: PublishedWorkKind.ych);
      expect(rows, hasLength(1));
      expect(rows.single.host, expectedHost());
      expect(rows.single.postId, 42);
      expect(rows.single.kind, PublishedWorkKind.ych);
      expect(rows.single.url, expectedUrl(post));
      expect(rows.single.title, 'A test post');
      expect(rows.single.thumbnailUrl, 'https://example.com/preview.jpg');
      expect(rows.single.nsfw, isFalse);
    });

    displayTest('Save as YCH twice reports already-saved', (tester) async {
      final Post post = testPost();
      await pumpActions(tester, post);

      await openMenu(tester);
      await choose(tester, 'Save as YCH');
      await dismissSnackbars(tester);

      await openMenu(tester);
      await choose(tester, 'Save as YCH');

      expect(find.text('Already saved as YCH'), findsOneWidget);
      expect(
        await repository.allManualPublished(kind: PublishedWorkKind.ych),
        hasLength(1),
      );
    });

    displayTest(
      'marked post sent to a folder is not re-imported as manual (§140)',
      (tester) async {
        final Post post = testPost();
        await repository.setMark(
          expectedHost(),
          post.id,
          PublishedWorkKind.artwork,
        );
        const SectionFolder folder = SectionFolder(
          id: 'artworks-furry-folder',
          section: 'artworks',
          title: 'Furry',
        );
        await SectionFoldersStore.add(folder);
        addTearDown(() => SectionFoldersStore.remove(folder.id));

        await pumpActions(tester, post);
        await openMenu(tester);
        await choose(tester, 'Save as Artwork');
        expect(find.text('Import into Artwork'), findsOneWidget);
        await tester.tap(find.text('Furry'));
        await env.settle(tester);

        expect(find.text('Already saved as Artwork'), findsOneWidget);
        expect(
          await repository.allManualPublished(kind: PublishedWorkKind.artwork),
          isEmpty,
        );
        expect((await SectionFoldersStore.byId(folder.id))?.itemIds, [
          publishedPostFolderItemId(expectedHost(), post.id),
        ]);
      },
    );

    displayTest('saving as one kind does not block another kind', (
      tester,
    ) async {
      final Post post = testPost();
      await pumpActions(tester, post);

      await openMenu(tester);
      await choose(tester, 'Save as YCH');
      await dismissSnackbars(tester);

      await openMenu(tester);
      await choose(tester, 'Save as Commission');

      expect(find.text('Saved as Commission'), findsOneWidget);
      expect(
        await repository.allManualPublished(kind: PublishedWorkKind.ych),
        hasLength(1),
      );
      expect(
        await repository.allManualPublished(kind: PublishedWorkKind.commission),
        hasLength(1),
      );
    });

    displayTest('Copy link puts the post URL on the clipboard', (tester) async {
      final Post post = testPost();
      await pumpActions(tester, post);
      await openMenu(tester);
      await choose(tester, 'Copy link');

      expect(find.text('Link copied'), findsOneWidget);
      // The test binding has no engine clipboard, so the copied
      // text is read back from the platform-channel mock (see
      // `setUp` above), not from `Clipboard.getData`.
      expect(copiedText, expectedUrl(post));
    });

    displayTest('choosing an action closes the menu', (tester) async {
      await pumpActions(tester, testPost());
      await openMenu(tester);
      await choose(tester, 'Copy link');

      expect(find.text('Save to References'), findsNothing);
      expect(find.text('Copy link'), findsNothing);
    });
  });

  group('guest', () {
    setUp(() async => start(loggedIn: false));

    tearDown(() => env.dispose());

    displayTest('guest: "+" shows, heart stays hidden', (tester) async {
      await pumpActions(tester, testPost());

      expect(find.byIcon(Icons.add), findsOneWidget);
      expect(find.byIcon(Icons.favorite), findsNothing);
    });
  });
}
