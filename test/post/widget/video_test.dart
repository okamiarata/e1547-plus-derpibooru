import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/video.dart';

void main() {
  const duration = Duration(minutes: 1);
  const step = Duration(seconds: 10);

  Duration seek(Duration position, Duration offset, {Duration? total}) =>
      videoSeekTarget(
        position: position,
        duration: total ?? duration,
        offset: offset,
      );

  group('videoSeekTarget', () {
    test('holds at the start for an offset past it', () {
      expect(seek(step - const Duration(seconds: 1), -step), Duration.zero);
    });

    test('holds at the end for an offset past it', () {
      expect(
        seek(duration - step + const Duration(seconds: 1), step),
        duration,
      );
    });

    test('holds at either end for an offset past it', () {
      expect(seek(Duration.zero, -step), Duration.zero);
      expect(seek(duration, step), duration);
    });

    test('moves by the offset while both ends are clear', () {
      const middle = Duration(seconds: 30);
      expect(seek(middle, -step), middle - step);
      expect(seek(middle, step), middle + step);
    });

    test('moves forward while the duration is still unknown', () {
      expect(seek(step, step, total: Duration.zero), step * 2);
    });
  });

  group('videoTime', () {
    test('shows minutes and seconds below an hour', () {
      expect(videoTime(const Duration(minutes: 4, seconds: 5)), '04:05');
    });

    test('shows hours for an hour and longer', () {
      expect(
        videoTime(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
    });
  });

  testWidgets('audio player button stays natural size, one volume', (
    tester,
  ) async {
    final VideoService videos = fakeVideoService();
    addTearDown(videos.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: videos,
        child: const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: MediaAudioPlayer(
                url: 'https://example.com/song.mp3',
                cover: ColoredBox(color: Colors.red),
              ),
            ),
          ),
        ),
      ),
    );
    final Size button = tester.getSize(find.byType(VideoButton));
    expect(button.width, lessThan(160));
    expect(button.height, lessThan(160));
    expect(find.byType(VideoServiceVolumeControl), findsOneWidget);
  });

  testWidgets('audio player fits landscape height with its bar visible', (
    tester,
  ) async {
    final VideoService videos = fakeVideoService();
    addTearDown(videos.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: videos,
        child: MaterialApp(
          home: Scaffold(
            body: ScaffoldFrame(
              controller: ScaffoldFrameController(),
              child: const SizedBox(
                width: 800,
                height: 360,
                child: MediaAudioPlayer(
                  url: 'https://example.com/song.mp3',
                  cover: ColoredBox(color: Colors.red),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final Rect bar = tester.getRect(find.byType(VideoBar));
    expect(bar.bottom, lessThanOrEqualTo(360));
    expect(bar.top, greaterThan(0));
    // The audio bar does not fade with the hidden frame.
    expect(
      find.ancestor(
        of: find.byType(Slider),
        matching: find.byType(AnimatedOpacity),
      ),
      findsNothing,
    );
  });

  testWidgets('video bar times keep fixed size through a hero flight', (
    tester,
  ) async {
    final VideoService videos = fakeVideoService();
    final VideoPlayer player = VideoPlayer(
      platformPlayer: FakePlatformPlayer(),
    );
    addTearDown(() async {
      await player.dispose();
      videos.dispose();
    });
    await player.seek(const Duration(minutes: 1, seconds: 8));

    Widget side(Size size) => Align(
      alignment: Alignment.topLeft,
      child: SizedBox.fromSize(
        size: size,
        child: ContentHero(
          tag: 'audio',
          content: const FittedContent(fit: BoxFit.contain, aspectRatio: 1),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: VideoBar(player: player, showFullscreen: false),
          ),
        ),
      ),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: videos,
        child: MaterialApp(home: Scaffold(body: side(const Size(320, 320)))),
      ),
    );
    final NavigatorState navigator = tester.state(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(body: side(const Size(800, 360))),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    for (final String label in ['01:08', '00:00']) {
      final Finder text = find.text(label);
      expect(text, findsWidgets);
      for (final Element element in text.evaluate()) {
        final Text widget = element.widget as Text;
        expect(widget.style?.fontSize, 14);
        expect(widget.textScaler, TextScaler.noScaling);
        expect(tester.getSize(find.byWidget(widget)).height, lessThan(20));
      }
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a video bar rebuilt with another player shows that player', (
    tester,
  ) async {
    final VideoService videos = fakeVideoService();
    final VideoPlayer first = VideoPlayer(platformPlayer: FakePlatformPlayer());
    final VideoPlayer second = VideoPlayer(
      platformPlayer: FakePlatformPlayer(),
    );
    addTearDown(() async {
      await first.dispose();
      await second.dispose();
      videos.dispose();
    });
    await second.seek(const Duration(seconds: 5));

    Widget bar(VideoPlayer player) => ChangeNotifierProvider.value(
      value: videos,
      child: MaterialApp(
        home: Scaffold(body: VideoBar(player: player)),
      ),
    );

    await tester.pumpWidget(bar(first));
    expect(find.text('00:05'), findsNothing);

    await tester.pumpWidget(bar(second));

    expect(find.text('00:05'), findsOneWidget);

    await first.seek(const Duration(seconds: 9));
    await tester.pump();

    expect(find.text('00:05'), findsOneWidget);

    await second.seek(const Duration(seconds: 7));
    await tester.pump();

    expect(find.text('00:07'), findsOneWidget);
  });
}
