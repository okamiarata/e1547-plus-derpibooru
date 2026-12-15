import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §426 Bronies Radio: OnlineRadioBox `StreamURL='…'`
/// assignment, saved-station re-resolve shape, synthetic
/// detail without Follow/Save, and the app-shell bar
/// without an Overlay ancestor.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() => PlaylistPlayback.instance.clear());

  test('§426 StreamURL assignment resolves the real stream', () {
    const String html = """
<html><body><script>
StreamURL='https://stream.example.net/bronies';
var other = "https://cdn.example.org/fallback.mp3";
</script></body></html>""";
    final List<String> urls = extractRadioStreamUrls(
      html,
      baseUrl:
          'http://p.onlineradiobox.com/mx/bronies/player/?played=1&cs=mx.bronies&os=android',
    );
    expect(urls.first, 'https://stream.example.net/bronies');
  });

  test('§426 player page falls back to the station page', () {
    expect(
      radioStationPageFallbackUrl(
        'http://p.onlineradiobox.com/mx/bronies/player/?cs=mx.bronies',
      ),
      'http://p.onlineradiobox.com/mx/bronies/',
    );
    expect(
      radioStationPageFallbackUrl('https://example.com/stream.mp3'),
      isNull,
    );
  });

  testWidgets('§426 radio detail has no Follow or Save duplicate', (
    tester,
  ) async {
    const item = PlaylistItem(
      id: 7,
      title: 'Bronies Radio',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.radio,
      artist: 'p.onlineradiobox.com',
      sourceHost: 'p.onlineradiobox.com',
      url: 'https://stream.example.net/bronies',
    );
    final Post post = playlistItemPost(item);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MultimediaDetailScope(
            synthetic: true,
            child: Column(
              children: [
                ArtistDisplay(post: post),
                DescriptionDisplay(post: post),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('p.onlineradiobox.com'), findsWidgets);
    expect(find.text('Follow'), findsNothing);
    expect(find.text('Subscribe'), findsNothing);
    expect(find.text('Save to Multimedia'), findsNothing);
    expect(find.text('Listen on Multimedia'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('§426 playback bar builds with no Overlay ancestor', (
    tester,
  ) async {
    const item = PlaylistItem(
      id: 426,
      title: 'Bronies Radio',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.radio,
      url: 'https://stream.example.net/bronies',
    );
    PlaylistPlayback.instance.start(item, item.playableUrl);
    // No MaterialApp/Navigator: like the app shell Stack.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(390, 800)),
          child: Material(
            child: ChangeNotifierProvider<VideoService>.value(
              value: fakeVideoService(),
              child: const Align(
                alignment: Alignment.bottomCenter,
                child: PlaylistPlaybackBar(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Bronies Radio'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 26));
    expect(tester.takeException(), isNull);
  });
}
