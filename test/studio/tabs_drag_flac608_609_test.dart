import 'dart:io';

import 'package:e1547/app/data/drag_item.dart';
import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/widget/workspace_tabs.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/playlist.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §606-§609: drag & drop, FLAC import, Linux identity,
/// workspace tabs with per-tab source independence.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('§607 FLAC and friends import by extension and magic', () {
    for (final String name in [
      'song.flac',
      'song.FLAC',
      'a.opus',
      'a.ogg',
      'a.wav',
      'a.m4a',
      'a.mp3',
      'a.aac',
    ]) {
      expect(playlistMediaKindFor(name), PlaylistMediaKind.audio, reason: name);
    }
    for (final String name in ['v.mp4', 'v.webm', 'v.mkv', 'v.mov', 'v.avi']) {
      expect(playlistMediaKindFor(name), PlaylistMediaKind.video, reason: name);
    }
    expect(playlistMediaKindFor('notes.txt'), isNull);
    // Misnamed / extensionless FLAC still imports.
    expect(
      playlistMediaKindForMagic('fLaC'.codeUnits),
      PlaylistMediaKind.audio,
    );
    expect(
      playlistMediaKindForMagic('OggS'.codeUnits),
      PlaylistMediaKind.audio,
    );
    expect(
      playlistMediaKindForMagic([0, 0, 0, 24, ...'ftyp'.codeUnits]),
      PlaylistMediaKind.video,
    );
    expect(playlistMediaKindForMagic('hello world!'.codeUnits), isNull);
  });

  test('§608 Linux identity is FluffyHoofs, not e1547', () {
    final String cmake = File('linux/CMakeLists.txt').readAsStringSync();
    expect(cmake, contains('set(BINARY_NAME "fluffyhoofs")'));
    expect(cmake, contains('xyz.okamiarata.fluffyhoofs'));
    final String desktop = File(
      'linux/packaging/xyz.okamiarata.fluffyhoofs.desktop',
    ).readAsStringSync();
    expect(desktop, contains('Name=FluffyHoofs'));
    expect(desktop, contains('Exec=fluffyhoofs %u'));
    expect(desktop, contains('StartupWMClass=xyz.okamiarata.fluffyhoofs'));
    expect(desktop, contains('Exec=fluffyhoofs --new-window'));
    expect(File('linux/packaging/fluffyhoofs.png').existsSync(), isTrue);
    expect(File('linux/packaging/fluffyhoofs.spec').existsSync(), isTrue);
    expect(
      File('linux/packaging/xyz.okamiarata.fluffyhoofs.yaml').existsSync(),
      isTrue,
    );
    final String runner = File(
      'linux/runner/my_application.cc',
    ).readAsStringSync();
    expect(runner, contains('"FluffyHoofs"'));
    expect(runner, contains('fluffyhoof/external_drop'));
  });

  test('§609 tab specs round-trip; detached args parse', () {
    const List<WorkspaceTabSpec> specs = [
      WorkspaceTabSpec(mode: DrawerMode.creator, identityId: 7, route: '/x'),
      WorkspaceTabSpec(mode: DrawerMode.feeds, identityId: 9),
    ];
    final List<WorkspaceTabSpec> back = WorkspaceTabSpec.decodeList(
      WorkspaceTabSpec.encodeList(specs),
    );
    expect(back.length, 2);
    expect(back.first.mode, DrawerMode.creator);
    expect(back.first.identityId, 7);
    expect(back.last.identityId, 9);
    DetachedTabArgs.parse(['--fluffyhoofs-tab', 'feeds', '42', '/search']);
    expect(DetachedTabArgs.isDetached, isTrue);
    expect(DetachedTabArgs.mode, DrawerMode.feeds);
    expect(DetachedTabArgs.identityId, 42);
  });

  testWidgets('§609 tabs independent; §605/606 source per panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    settings.identity.value = 1;
    final destinations = [
      NamedRouterDrawerDestination(
        name: 'Home',
        path: '/',
        builder: (context) {
          final DrawerModeScope? scope = DrawerModeScope.maybeOf(context);
          return Scaffold(
            body: Column(
              children: [
                Text(
                  'mode=${scope?.mode.name} identity=${scope?.identityId}',
                ),
                ElevatedButton(
                  onPressed: () => activateIdentityForPanel(context, 99),
                  child: const Text('switch source'),
                ),
              ],
            ),
          );
        },
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: MultiProvider(
          providers: [
            Provider<Settings>.value(value: settings),
            NavigationProvider(destinations: destinations),
          ],
          child: const WorkspaceTabsLayout(
            child: Scaffold(body: Text('primary app')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('primary app'), findsOneWidget);

    // New tab: own mode/source, independent stack.
    await tester.tap(find.byTooltip('New tab'));
    await tester.pumpAndSettle();
    expect(settings.workspaceTabSpecs.length, 1);
    expect(settings.activeWorkspaceTab.value, 1);
    expect(find.textContaining('identity=1'), findsOneWidget);

    // Switching source inside the tab moves ONLY the tab:
    // primary identity and split identity stay put.
    await tester.tap(find.text('switch source'));
    await tester.pumpAndSettle();
    expect(settings.workspaceTabSpecs.single.identityId, 99);
    expect(settings.identity.value, 1);
    expect(settings.splitViewIdentity.value, 0);

    // Second tab with another mode, then reorder + close.
    settings.workspaceTabSpecs = [
      ...settings.workspaceTabSpecs,
      const WorkspaceTabSpec(mode: DrawerMode.feeds, identityId: 5),
    ];
    await tester.pumpAndSettle();
    expect(settings.workspaceTabSpecs.length, 2);
    // Close the feeds tab via its chip close icon (last).
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    expect(settings.workspaceTabSpecs.length, 1);
    expect(settings.workspaceTabSpecs.single.identityId, 99);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§606 dropping a post on the tab bar opens a new tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    final Post post = Post(
      id: 123,
      file: 'https://example.com/a.png',
      sample: null,
      preview: null,
      width: 100,
      height: 100,
      ext: 'png',
      size: 1,
      variants: null,
      tags: const {},
      uploaderId: 1,
      uploaderName: 'a',
      createdAt: DateTime(2026),
      updatedAt: null,
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.s,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      sources: const [],
      description: '',
      pools: null,
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: false,
        children: [],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: MultiProvider(
          providers: [
            Provider<Settings>.value(value: settings),
            NavigationProvider(
              destinations: [
                NamedRouterDrawerDestination(
                  name: 'Home',
                  path: '/',
                  builder: (_) => const Scaffold(body: Text('tab home')),
                ),
              ],
            ),
          ],
          child: WorkspaceTabsLayout(
            child: Scaffold(
              body: LongPressDraggable<FluffyDragItem>(
                data: FluffyDragItem(
                  post: post,
                  mode: DrawerMode.creator,
                  identityId: 3,
                ),
                feedback: const Material(child: Text('dragging')),
                child: const Text('drag me'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Offset start = tester.getCenter(find.text('drag me'));
    final Offset target = tester.getCenter(find.byIcon(Icons.open_in_new));
    final TestGesture gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(target);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(settings.workspaceTabSpecs.length, 1);
    expect(settings.workspaceTabSpecs.single.mode, DrawerMode.creator);
    expect(settings.workspaceTabSpecs.single.identityId, 3);
  });

  testWidgets('§612 SnackBar shows only in its own panel', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            Expanded(
              child: ScaffoldMessenger(
                child: Scaffold(
                  body: Builder(
                    builder: (context) => ElevatedButton(
                      onPressed: () => ScaffoldMessenger.of(context)
                          .showSnackBar(
                            const SnackBar(
                              content: Text('Bookmarked locally'),
                            ),
                          ),
                      child: const Text('bookmark A'),
                    ),
                  ),
                ),
              ),
            ),
            const Expanded(
              child: ScaffoldMessenger(
                child: Scaffold(body: Text('panel B')),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('bookmark A'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Bookmarked locally'), findsOneWidget);
  });
}
