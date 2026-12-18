import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §427: Streaming sources are not chips inside the
/// section; the sources button at the top opens the
/// bottom sheet (like Feeds/Gallery) with the sources,
/// Add source and Manage multimedia accounts.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StreamingSourcesRepository sources;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    sources = StreamingSourcesRepository(database: env.sqlite);
    await sources.add(
      const StreamingSource(
        name: 'My Jellyfin',
        kind: StreamingSourceKind.jellyfin,
        baseUrl: 'https://jelly.example.com',
      ),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  testWidgets('§427 sources button opens sheet, no chips in section', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const PlaylistPage(
          title: 'Streaming',
          initialSection: PlaylistSection.streaming,
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    // No source chips/panel inside the section.
    expect(find.text('My Jellyfin'), findsNothing);
    expect(find.byType(InputChip), findsNothing);
    expect(find.textContaining('My servers'), findsNothing);
    // Sources button at the top opens the bottom sheet.
    await tester.tap(find.byTooltip('Sources'));
    await env.settle(tester, animating: true);
    expect(find.text('Sources'), findsWidgets);
    expect(find.text('My Jellyfin'), findsOneWidget);
    // §674: Streaming labels are its own, exactly.
    expect(find.text('Add streaming sources'), findsOneWidget);
    expect(find.text('Manage streaming sources'), findsOneWidget);
    expect(find.text('Manage multimedia accounts'), findsNothing);
    await tester.tap(find.text('Manage streaming sources'));
    await env.settle(tester, animating: true);
    expect(find.text('Manage streaming sources'), findsWidgets);
    expect(find.text('My Jellyfin'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§428 Multimedia Home sources button opens sheet', (
    tester,
  ) async {
    await sources.add(
      const StreamingSource(
        name: 'Home Jellyfin',
        kind: StreamingSourceKind.jellyfin,
        baseUrl: 'https://home.example.com',
      ),
    );
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const MultimediaHomePage(),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Multimedia Home'), findsOneWidget);
    // §428: the sources button is at the top of Home too,
    // not only inside the Multimedia sections.
    expect(find.byTooltip('Sources'), findsOneWidget);
    expect(find.text('Home Jellyfin'), findsNothing);
    await tester.tap(find.byTooltip('Sources'));
    await env.settle(tester, animating: true);
    expect(find.text('Sources'), findsWidgets);
    // §674: Gallery toggles sit on top; scroll the sheet.
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await env.settle(tester, animating: true);
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await env.settle(tester, animating: true);
    expect(find.text('Home Jellyfin'), findsOneWidget);
    expect(find.text('Add Sources'), findsOneWidget);
    expect(find.text('Manage multimedia accounts'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§430 sheet only audio/video Gallery sources, exact labels', (
    tester,
  ) async {
    final IdentityRepository identities = IdentityRepository(env.sqlite);
    // §674: Gallery accounts show once activated for
    // Music/Video (the Add-from-gallery switches).
    for (final String host in [
      'https://e-hentai.org',
      'https://exhentai.org',
      'https://tailspace.com',
      'https://www.f-list.net',
      'https://booth.pm',
      'https://artistalley.org',
      'https://commissions.gg',
      'https://sofurry.com',
      'https://derpibooru.org',
    ]) {
      final Identity added = await identities.add(
        IdentityRequest(host: host, username: 'okami430'),
      );
      for (final MultimediaSourceCategory category in [
        MultimediaSourceCategory.music,
        MultimediaSourceCategory.video,
      ]) {
        await MultimediaGalleryActivations().setActive(
          added.id,
          category,
          true,
        );
      }
    }
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const MultimediaHomePage(),
        providers: [
          Provider<AppStorage>.value(value: storage),
          ChangeNotifierProvider<TraitsClient>.value(
            value: TraitsClient(database: env.sqlite),
          ),
        ],
      ),
    );
    await env.settle(tester, animating: true);
    await tester.tap(find.byTooltip('Sources'));
    await env.settle(tester, animating: true);
    await tester.scrollUntilVisible(
      find.text('sofurry.com'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await env.settle(tester, animating: true);
    // Incompatible Gallery accounts never appear.
    for (final String host in [
      'e-hentai.org',
      'exhentai.org',
      'tailspace.com',
      'f-list.net',
      'booth.pm',
      'artistalley.org',
      'commissions.gg',
    ]) {
      expect(find.text(host), findsNothing, reason: host);
    }
    // Compatible ones carry their exact capability label.
    expect(find.text('sofurry.com'), findsOneWidget);
    expect(find.text('Music source'), findsOneWidget);
    expect(find.textContaining('Music / Video'), findsNothing);
    expect(find.text('derpibooru.org'), findsOneWidget);
    // SoFurry and Derpibooru each carry their own Video label.
    expect(find.text('Video source'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('§431 sources filtered by section, Home shows all', (
    tester,
  ) async {
    for (final (String name, StreamingSourceKind kind) in [
      ('Music Src431', StreamingSourceKind.soundcloud),
      ('Video Src431', StreamingSourceKind.youtube),
      ('Radio Src431', StreamingSourceKind.radio),
      ('Podcast Src431', StreamingSourceKind.podcastRss),
      ('Streaming Src431', StreamingSourceKind.jellyfin),
    ]) {
      await sources.add(
        StreamingSource(
          name: name,
          kind: kind,
          baseUrl: 'https://example.com/${kind.name}',
        ),
      );
    }
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> openSheet(Widget page) async {
      await tester.pumpWidget(
        env.app(
          page,
          providers: [
            Provider<AppStorage>.value(value: storage),
            ChangeNotifierProvider<TraitsClient>.value(
              value: TraitsClient(database: env.sqlite),
            ),
          ],
        ),
      );
      await env.settle(tester, animating: true);
      await tester.tap(find.byTooltip('Sources'));
      await env.settle(tester, animating: true);
      await tester.drag(find.byType(ListView).last, const Offset(0, -900));
      await env.settle(tester, animating: true);
      await tester.drag(find.byType(ListView).last, const Offset(0, -900));
      await env.settle(tester, animating: true);
    }

    // Music: only music sources (+ Gallery with music).
    await openSheet(
      PlaylistPage(
        key: UniqueKey(),
        title: 'Music',
        initialSection: PlaylistSection.audio,
      ),
    );
    expect(find.text('Music Src431'), findsOneWidget);
    expect(find.text('sofurry.com'), findsOneWidget);
    for (final String absent in [
      'Video Src431',
      'Radio Src431',
      'Podcast Src431',
      'Streaming Src431',
      'derpibooru.org',
    ]) {
      expect(find.text(absent), findsNothing, reason: absent);
    }
    await tester.tap(find.byTooltip('Close'));
    await env.settle(tester, animating: true);

    // Video: only video sources (+ Gallery with video).
    await openSheet(
      PlaylistPage(
        key: UniqueKey(),
        title: 'Video',
        initialSection: PlaylistSection.video,
      ),
    );
    expect(find.text('Video Src431'), findsOneWidget);
    expect(find.text('derpibooru.org'), findsOneWidget);
    expect(find.text('sofurry.com'), findsOneWidget);
    for (final String absent in [
      'Music Src431',
      'Radio Src431',
      'Podcast Src431',
      'Streaming Src431',
    ]) {
      expect(find.text(absent), findsNothing, reason: absent);
    }
    await tester.tap(find.byTooltip('Close'));
    await env.settle(tester, animating: true);

    // Radio/Podcasts/Streaming: only their own, no Gallery.
    for (final (PlaylistSection section, String present) in [
      (PlaylistSection.radio, 'Radio Src431'),
      (PlaylistSection.podcast, 'Podcast Src431'),
      (PlaylistSection.streaming, 'Streaming Src431'),
    ]) {
      await openSheet(
        PlaylistPage(
          key: UniqueKey(),
          title: section.label,
          initialSection: section,
        ),
      );
      expect(find.text(present), findsOneWidget, reason: present);
      expect(find.text('sofurry.com'), findsNothing);
      expect(find.text('Music Src431'), findsNothing);
      await tester.tap(find.byTooltip('Close'));
      await env.settle(tester, animating: true);
    }

    // Home: every compatible source.
    await openSheet(const MultimediaHomePage());
    for (final String present in [
      'Music Src431',
      'Video Src431',
      'Radio Src431',
      'Podcast Src431',
      'Streaming Src431',
      'sofurry.com',
      'derpibooru.org',
    ]) {
      expect(find.text(present), findsOneWidget, reason: present);
    }
    expect(tester.takeException(), isNull);
  });
}
