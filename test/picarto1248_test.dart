import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1248 (Okami 2026-12-30 16:51 CST PC Streaming:
/// «Y ahora picarto me da error al reproducir un
/// stream», LIVE detail, bar «Stream could not
/// play», source edge…/golive%2Brickgriffin/
/// index.m3u8): both HLS constructors encoded the
/// stream_name `golive+<channel>` with
/// Uri.encodeComponent, turning the plus into %2B.
/// Amendment (Okami 16:53 CST: another live with
/// the same %2B form played at 00:03): intermittent
/// per stream/edge, not total; literal plus is the
/// site player's form, kept as hardening, not the
/// proven sole cause.
void main() {
  final Map<String, Object> detail = {
    'channel': {'id': 7, 'private': false},
    'getMultiStreams': {
      'streams': [
        {'channelId': 7, 'stream_name': 'golive+rickgriffin'},
      ],
    },
    'getLoadBalancerUrl': {
      'url': 'https://edge1-us-miami.picarto.tv',
    },
  };

  test('§1248 both HLS legs keep the literal golive+ name', () {
    const String expected =
        'https://edge1-us-miami.picarto.tv/stream/hls/'
        'golive+rickgriffin/index.m3u8';
    // Streaming resolver (§677).
    expect(parsePicartoHlsUrl(detail), expected);
    // Desktop integrated resolver (§895).
    expect(picartoStreamFromDetailData(detail), expected);
    // Other reserved characters stay encoded.
    expect(picartoHlsStreamNamePath('golive+a/b c'), 'golive+a%2Fb%20c');
  });

  test('§1248 legacy %2B live URL normalizes, recording untouched', () {
    expect(
      resolveMediaUrl(
        'https://edge1-us-miami.picarto.tv/stream/hls/'
        'golive%2Brickgriffin/index.m3u8',
      ),
      'https://edge1-us-miami.picarto.tv/stream/hls/'
      'golive+rickgriffin/index.m3u8',
    );
    // A recording file name legitimately carries
    // govod%2bgolive+… byte-exact from the site.
    const String recording =
        'https://recording-eu-1.picarto.tv/stream/hls/'
        'govod%2bgolive+Chan_2026.01.01.mkv/index.m3u8';
    expect(resolveMediaUrl(recording), recording);
    // Another host is never rewritten.
    const String other =
        'https://example.com/stream/hls/golive%2Bchan/index.m3u8';
    expect(resolveMediaUrl(other), other);
  });

  test('§1248 Picarto media/integrated headers, no session', () {
    final Map<String, String>? media = mediaHttpHeaders(
      'https://edge1-us-miami.picarto.tv/stream/hls/'
      'golive+rickgriffin/index.m3u8',
    );
    expect(media?['Referer'], 'https://picarto.tv/');
    expect(media?.containsKey('Cookie'), isFalse);
    expect(media?.containsKey('Authorization'), isFalse);
    final Map<String, String> integrated = integratedStreamHeaders(
      DesktopIntegratedKind.picarto,
    );
    expect(integrated['Referer'], 'https://picarto.tv/');
    expect(integrated['Origin'], 'https://picarto.tv');
    expect(integrated.containsKey('Cookie'), isFalse);
    // References keep their routes.
    expect(
      desktopIntegratedKind('https://picarto.tv/rickgriffin'),
      DesktopIntegratedKind.picarto,
    );
    expect(
      desktopIntegratedKind('https://www.twitch.tv/somechannel'),
      DesktopIntegratedKind.twitch,
    );
    final String streaming = File(
      'lib/studio/data/streaming_sources.dart',
    ).readAsStringSync();
    expect(streaming, contains('picartoHlsStreamNamePath(streamName)'));
    expect(streaming, isNot(contains('golive%2B')));
  });
}
