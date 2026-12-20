import 'dart:io';

import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §724 (Okami 2026-12-19 20:04 CST): Streaming is a
/// full mode, not a Multimedia section — no Personal
/// source; entering the mode opens the Home of the
/// last selected Streaming source, like Gallery/Manga.
/// The capture showed At a glance/Pinned, "No music or
/// video yet", Add music and Multimedia copy.
StreamingSource src(
  int id,
  StreamingSourceKind kind, {
  MultimediaSourceCategory? category,
  bool nsfw = false,
}) => StreamingSource(
  id: id,
  name: kind.name,
  kind: kind,
  baseUrl: '',
  categoryOverride: category,
  nsfw: nsfw,
);

void main() {
  group('§724 Streaming Home is the last selected source', () {
    final twitch = src(1, StreamingSourceKind.twitch);
    final kick = src(2, StreamingSourceKind.kick);
    final youtubeMusic = src(
      3,
      StreamingSourceKind.youtube,
      category: MultimediaSourceCategory.music,
    );

    test('remembered source wins over list order', () {
      expect(
        streamingHomeSource(
          [twitch, kick],
          streamingActiveSourceRow(kick),
          hideNsfw: false,
        ),
        kick,
      );
    });

    test('none remembered: first Streaming source opens', () {
      expect(
        streamingHomeSource([youtubeMusic, twitch, kick], '', hideNsfw: false),
        twitch,
      );
    });

    test('remembered source removed: falls back to first added', () {
      expect(
        streamingHomeSource(
          [twitch],
          streamingActiveSourceRow(kick),
          hideNsfw: false,
        ),
        twitch,
      );
    });

    test('none added: null, the honest empty state', () {
      expect(streamingHomeSource(const [], '', hideNsfw: false), isNull);
      expect(streamingHomeSource([youtubeMusic], '', hideNsfw: false), isNull);
    });

    test('NSFW source never auto-opens while NSFW is hidden', () {
      final hanime = src(
        4,
        StreamingSourceKind.hanime,
        category: MultimediaSourceCategory.streaming,
        nsfw: true,
      );
      expect(streamingHomeSource([hanime], '', hideNsfw: true), isNull);
      expect(streamingHomeSource([hanime, twitch], '', hideNsfw: true), twitch);
      // But an explicitly remembered source still opens.
      expect(
        streamingHomeSource(
          [hanime],
          streamingActiveSourceRow(hanime),
          hideNsfw: true,
        ),
        hanime,
      );
    });
  });

  group('§724 Personal leaves Streaming, stays in Multimedia', () {
    test('sheet Personal visibility', () {
      expect(
        multimediaSheetShowsPersonal(MultimediaSourceCategory.streaming, null),
        isFalse,
      );
      expect(
        multimediaSheetShowsPersonal(null, streamingModeCategories),
        isFalse,
      );
      expect(
        multimediaSheetShowsPersonal(null, multimediaModeCategories),
        isTrue,
      );
      expect(
        multimediaSheetShowsPersonal(MultimediaSourceCategory.music, null),
        isTrue,
      );
      expect(
        multimediaSheetShowsPersonal(MultimediaSourceCategory.video, null),
        isTrue,
      );
      expect(multimediaSheetShowsPersonal(null, null), isTrue);
    });

    test('navigation: Streaming Home/Search are the source, '
        'Multimedia Home unchanged', () {
      final String navigation = File(
        'lib/app/data/navigation.dart',
      ).readAsStringSync();
      expect(
        navigation,
        contains(
          'DrawerMode.streaming => const StreamingSectionPage(\n'
          '        mode: StreamingBrowseMode.newStreams,\n'
          '      ),',
        ),
      );
      expect(
        navigation,
        isNot(contains('MultimediaHomePage(streamingMode: true)')),
      );
      // Multimedia keeps its Personal Home.
      expect(
        navigation,
        contains('DrawerMode.multimedia => MultimediaHomePage('),
      );
      // Gallery/Manga Home unchanged.
      expect(navigation, contains('DrawerMode.viewer => const HomePage()'));
      expect(navigation, contains('DrawerMode.manga => const HomePage()'));
    });

    test('empty state copy is Streaming-only, Add/Manage present', () {
      final String widget = File(
        'lib/studio/widget/streaming_sources.dart',
      ).readAsStringSync();
      expect(widget, contains('No Streaming source yet'));
      expect(widget, contains('MultimediaSourceCategory.streaming.addLabel'));
      expect(
        widget,
        contains('MultimediaSourceCategory.streaming.manageLabel'),
      );
      expect(widget, contains('multimediaSheetShowsPersonal('));
    });
  });
}
