import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../_support/harness.dart';
import '../_support/posts.dart';
import '../_support/video.dart';

/// §623 Private follow labeled; §624 queue from the
/// opened source/section; §625 X beside the title with
/// bigger controls; §626 expand/minimize fullscreen,
/// tap pause/resume, drag minimize; §627 origin account
/// immutable (SoFurry song, Follow 403 on another
/// account; selector vs menu two states).
void main() {
  setUpAll(() async => initializeTestApp());

  tearDown(() {
    PlaylistPlayback.instance.clear();
    PlaylistPlayback.instance.mode = PlaylistPlaybackMode.off;
    playbackExpanded.value = false;
    fullscreenMenuHiddenCount.value = 0;
  });

  testWidgets('§629 hover whitish on artist/tag/Subscribe surfaces', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Column(
            children: [
              HoverInkWell(onTap: () {}, child: const Text('culex')),
              ColoredCard(onTap: () {}, child: const Text('tag')),
              ActionButton(
                compact: true,
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Subscribe'),
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );
    final InkWell ink = tester.widget(find.byType(InkWell).first);
    expect(ink.hoverColor, Colors.white.withValues(alpha: 0.10));
    final MaterialButton subscribe = tester.widget(find.byType(MaterialButton));
    expect(subscribe.hoverColor, Colors.white.withValues(alpha: 0.10));
    expect(subscribe.textColor, isNotNull);
    // Tag card hover paints the whitish pressed tone.
    final TestGesture gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await gesture.addPointer(location: Offset.zero);
    await gesture.moveTo(tester.getCenter(find.text('tag')));
    await tester.pump();
    final DecoratedBox box = tester.widget(
      find
          .ancestor(of: find.text('tag'), matching: find.byType(DecoratedBox))
          .first,
    );
    final Color hovered = (box.decoration as BoxDecoration).color!;
    await gesture.moveTo(const Offset(700, 500));
    await tester.pump();
    final DecoratedBox box2 = tester.widget(
      find
          .ancestor(of: find.text('tag'), matching: find.byType(DecoratedBox))
          .first,
    );
    expect(hovered, isNot((box2.decoration as BoxDecoration).color));
    await gesture.removePointer();
  });

  testWidgets('§628 Home source button is Personal, never Gallery', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topRight,
            child: MultimediaSourcesButton(personal: true),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Personal'), findsOneWidget);
    expect(find.byIcon(Icons.folder_outlined), findsOneWidget);
    expect(find.byTooltip('Sources'), findsOneWidget);
  });

  testWidgets('§623 SoFurry Private follow is labeled', (tester) async {
    final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
    addTearDown(sqlite.close);
    SharedPreferences.setMockInitialValues({});
    final ValueNotifier<Traits> traits = ValueNotifier(
      const Traits(
        id: 1,
        userId: null,
        denylist: [],
        homeTags: '',
        avatar: null,
        perPage: null,
      ),
    );
    addTearDown(traits.dispose);
    final Client client = Client(
      identity: const Identity(
        id: 627,
        host: 'https://www.sofurry.com',
        username: 'okamiarata',
        headers: {soFurryWebsiteCookieHeader: 'session=test'},
      ),
      traits: traits,
      storage: AppStorage(
        preferences: await SharedPreferences.getInstance(),
        temporaryFiles: '.',
        queryCache: CachedQuery.asNewInstance(),
        sqlite: sqlite,
      ),
    );
    await tester.pumpWidget(
      Provider<Client>.value(
        value: client,
        child: const MaterialApp(
          home: Scaffold(
            body: Center(
              child: ArtistFollowButton(
                compact: true,
                user: User(
                  id: 1,
                  name: 'culex',
                  avatarId: null,
                  about: null,
                  stats: null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Follow'), findsOneWidget);
    expect(find.text('Private'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    // Long-press explains it, never Subscribe.
    await tester.longPress(find.text('Private'));
    await tester.pump();
    expect(find.textContaining('Private follow on SoFurry'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  });

  test('§624 queue keeps visible order, same kind only', () {
    final List<Post> posts = [
      samplePost(
        id: 1,
        ext: 'mp3',
        file: 'https://sofurry.example/1.mp3',
        uploaderName: 'culex',
      ).copyWith(description: 'First song'),
      samplePost(id: 2, ext: 'jpg', file: 'https://sofurry.example/2.jpg'),
      samplePost(
        id: 3,
        ext: 'mp3',
        file: 'https://sofurry.example/3.mp3',
        uploaderName: 'other',
      ).copyWith(description: 'Second song'),
      samplePost(id: 4, ext: 'mp4', file: 'https://sofurry.example/4.mp4'),
    ];
    final ({List<PlaylistItem> queue, int index}) result = mediaQueueForPost(
      posts,
      posts[2],
      host: 'https://www.sofurry.com',
    );
    expect(result.queue.map((item) => item.sourcePostId), [1, 3]);
    expect(result.index, 1);
    expect(result.queue.first.artist, 'culex');
    expect(result.queue.first.sourceHost, 'https://www.sofurry.com');
    // Bookmark/like id is the real source post id.
    expect(playlistItemPost(result.queue.first).id, 1);
  });

  testWidgets('§624 next/back page the context at the end', (tester) async {
    PlaylistItem song(int id) => PlaylistItem(
      id: id,
      title: 'Song $id',
      artist: 'culex',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.gallery,
      url: 'https://www.sofurry.com/view/$id',
      filePath: 'https://sofurry.example/$id.mp3',
      sourceHost: 'https://www.sofurry.com',
      sourcePostId: id,
    );
    final List<PlaylistItem> queue = [song(1), song(2)];
    int loads = 0;
    late BuildContext captured;
    final VideoService service = fakeVideoService();
    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<VideoService>.value(
          value: service,
          child: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    PlaylistPlayback.instance.start(
      queue.first,
      queue.first.playableUrl,
      queue: queue,
      queueIndex: 0,
      queueLoader: () async {
        loads++;
        return [song(3)];
      },
    );
    await playlistStep(captured, 1);
    expect(PlaylistPlayback.instance.item?.sourcePostId, 2);
    // At the loaded end the context pages first.
    await playlistStep(captured, 1);
    expect(loads, 1);
    expect(PlaylistPlayback.instance.item?.sourcePostId, 3);
    expect(PlaylistPlayback.instance.queue.length, 3);
    await playlistStep(captured, -1);
    expect(PlaylistPlayback.instance.item?.sourcePostId, 2);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });

  test('§635 cover-only SoFurry partials stay in queue', () {
    // List rows: ext mp3, file null (only JPG cover).
    final List<Post> posts = [
      samplePost(
        id: 11,
        ext: 'mp3',
        file: null,
        uploaderName: 'purrplecat',
      ).copyWith(description: 'A Good Book'),
      samplePost(
        id: 12,
        ext: 'mp3',
        file: null,
        uploaderName: 'other',
      ).copyWith(description: 'Next song'),
      samplePost(
        id: 13,
        ext: 'mp3',
        file: null,
        uploaderName: 'third',
      ).copyWith(description: 'Third song'),
    ];
    final ({List<PlaylistItem> queue, int index}) result = mediaQueueForPost(
      posts,
      posts.first,
      host: 'https://www.sofurry.com',
      playerKey: 'https://sofurry.example/11.mp3',
    );
    expect(result.queue.map((item) => item.sourcePostId), [11, 12, 13]);
    expect(result.index, 0);
  });

  testWidgets('§635 next resolves partial, dead end feeds back', (
    tester,
  ) async {
    PlaylistItem partial(int id) => PlaylistItem(
      title: 'Song $id',
      artist: 'purrplecat',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.gallery,
      url: 'https://www.sofurry.com/view/$id',
      filePath: id == 11 ? 'https://sofurry.example/11.mp3' : '',
      sourceHost: 'https://www.sofurry.com',
      sourcePostId: id,
    );
    final List<PlaylistItem> queue = [partial(11), partial(12)];
    late BuildContext captured;
    final VideoService service = fakeVideoService();
    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<VideoService>.value(
          value: service,
          child: Scaffold(
            body: Builder(
              builder: (context) {
                captured = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );
    PlaylistPlayback.instance.start(
      queue.first,
      queue.first.playableUrl,
      queue: queue,
      queueIndex: 0,
      queueResolver: (item) async => PlaylistItem(
        title: item.title,
        artist: item.artist,
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.gallery,
        url: item.url,
        filePath: 'https://sofurry.example/${item.sourcePostId}.mp3',
        sourceHost: item.sourceHost,
        sourcePostId: item.sourcePostId,
      ),
    );
    await playlistStep(captured, 1);
    expect(PlaylistPlayback.instance.item?.sourcePostId, 12);
    expect(
      PlaylistPlayback.instance.queue[1].playableUrl,
      'https://sofurry.example/12.mp3',
    );
    await playlistStep(captured, -1);
    expect(PlaylistPlayback.instance.item?.sourcePostId, 11);
    // Single-item queue: visible feedback, not silence.
    PlaylistPlayback.instance.start(
      queue.first,
      queue.first.playableUrl,
      queue: [queue.first],
      queueIndex: 0,
    );
    await playlistStep(captured, 1);
    await tester.pump();
    expect(find.text('No more items in this list.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });

  testWidgets('§625/§626 bar X+arrow in title row, fullscreen tap/drag', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const PlaylistItem song = PlaylistItem(
      id: 626,
      title: 'A very long song title that keeps going and going',
      artist: 'culex',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.file,
      filePath: '/music/song.mp3',
    );
    const PlaylistItem next = PlaylistItem(
      id: 627,
      title: 'Next',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.file,
      filePath: '/music/next.mp3',
    );
    PlaylistPlayback.instance.start(
      song,
      song.playableUrl,
      queue: const [song, next],
      queueIndex: 0,
    );
    final VideoService service = fakeVideoService();
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ChangeNotifierProvider<VideoService>.value(
        value: service,
        child: MenuNavigatorScope(
          navigatorKey: navigatorKey,
          child: MaterialApp(
            navigatorKey: navigatorKey,
            home: const Scaffold(
              body: Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: PlaylistPlaybackBar(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final VideoPlayer player = service.getVideo(song.playableUrl);
    await player.play();
    await tester.pump();

    // X and expand arrow share the title row, above the
    // controls row; controls got bigger icons/zones.
    final double titleDy = tester.getCenter(find.text('culex')).dy;
    final double closeDy = tester.getCenter(find.byIcon(Icons.close)).dy;
    final double arrowDy = tester
        .getCenter(find.byIcon(Icons.keyboard_arrow_up))
        .dy;
    final double playDy = tester.getCenter(find.byIcon(Icons.pause)).dy;
    expect(closeDy, lessThan(playDy));
    expect(arrowDy, lessThan(playDy));
    expect((closeDy - titleDy).abs(), lessThan(40));
    expect(
      tester.getCenter(find.byIcon(Icons.keyboard_arrow_up)).dx,
      lessThan(tester.getCenter(find.byIcon(Icons.close)).dx),
    );
    final IconButton playButton = tester.widget(
      find.ancestor(
        of: find.byIcon(Icons.pause),
        matching: find.byType(IconButton),
      ),
    );
    expect(playButton.iconSize, greaterThanOrEqualTo(30));
    expect(playButton.constraints?.minWidth, greaterThanOrEqualTo(46));
    final IconButton nextButton = tester.widget(
      find.ancestor(
        of: find.byIcon(Icons.skip_next),
        matching: find.byType(IconButton),
      ),
    );
    expect(nextButton.iconSize, greaterThanOrEqualTo(26));

    // Expand: same player/position, fullscreen cover.
    await tester.tap(find.byTooltip('Expand'));
    await tester.pump(const Duration(seconds: 2));
    expect(playbackExpanded.value, isTrue);
    expect(
      find.byWidgetPredicate(
        (w) => w is Icon && w.size == 160,
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    expect(player.state.playing, isTrue);

    // Tap media pauses and shows controls; tap resumes.
    // (Handler invoked directly: the bar overlay entry in
    // this harness absorbs hit tests over the route.)
    GestureDetector mediaGesture() => tester.widget(
      find
          .byWidgetPredicate(
            (w) => w is GestureDetector && w.onVerticalDragEnd != null,
            skipOffstage: false,
          )
          .last,
    );
    mediaGesture().onTap!();
    await tester.pump(const Duration(seconds: 1));
    expect(player.state.playing, isFalse);
    expect(fullscreenMenuHiddenCount.value, 0);
    mediaGesture().onTap!();
    await tester.pump(const Duration(seconds: 1));
    expect(player.state.playing, isTrue);

    // Drag down on the media minimizes, playback kept.
    mediaGesture().onVerticalDragStart!(
      DragStartDetails(globalPosition: const Offset(195, 422)),
    );
    mediaGesture().onVerticalDragUpdate!(
      DragUpdateDetails(
        globalPosition: const Offset(195, 642),
        delta: const Offset(0, 220),
      ),
    );
    mediaGesture().onVerticalDragEnd!(
      DragEndDetails(
        velocity: const Velocity(pixelsPerSecond: Offset(0, 400)),
        primaryVelocity: 400,
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(playbackExpanded.value, isFalse);
    expect(player.state.playing, isTrue);
    expect(find.byIcon(Icons.keyboard_arrow_up), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 26));
  });
}
