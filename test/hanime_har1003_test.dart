import 'dart:io';

import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1003 extensionless /hls/ manifest is the stream', () {
    // HAR hanime-play: GET hanime.tv/hls/<id>/<token>
    // 200 application/x-mpegurl, no .m3u8 anywhere.
    expect(
      hanimeStreamFromProbe('stream:https://hanime.tv/hls/1234/abcdef'),
      'https://hanime.tv/hls/1234/abcdef',
    );
    expect(
      hanimeStreamFromProbe('stream:https://example.com/hls/1234/abcdef'),
      isNull,
    );
    expect(hanimeStreamProbeJs, contains(r'hanime\.tv\/hls\/'));
    // Headers ride manifest, AES key and segments.
    final Map<String, String> headers = integratedStreamHeaders(
      DesktopIntegratedKind.hanime,
    );
    expect(headers['Referer'], 'https://hanime.tv/');
    expect(headers['Origin'], 'https://hanime.tv');
    expect(
      mediaHttpHeaders('https://ct.htv-services.com/sign.bin')?['Referer'],
      'https://hanime.tv/',
    );
    expect(
      mediaHttpHeaders(
        'https://x.htv-shadowkeeper.com/1/2/segs/0000.html',
      )?['Referer'],
      'https://hanime.tv/',
    );
  });

  test('§1003 Hanime heart syncs only signed in', () {
    StreamingSource source(String secret) => StreamingSource(
      name: 'Hanime',
      kind: StreamingSourceKind.hanime,
      baseUrl: 'https://hanime.tv',
      secret: secret,
    );
    expect(streamingLikeSyncsWithAccount(source('session')), isTrue);
    expect(streamingLikeSyncsWithAccount(source('')), isFalse);
    final String script = hanimeReactionScript(liked: true);
    expect(script, contains('boxicons:like-filled'));
    expect(script, contains('playlist_hentai_videos'));
    expect(script, contains('const wantFilled = true;'));
    expect(
      hanimeReactionScript(liked: false),
      contains('const wantFilled = false;'),
    );
  });

  test('§1003 probe and reaction JS parse', () async {
    final Directory dir = await Directory.systemTemp.createTemp('h1003');
    final File probe = File('${dir.path}/probe.js');
    await probe.writeAsString(
      'async function probe(post) {\n$hanimeStreamProbeJs\n}\n',
    );
    ProcessResult r = await Process.run('node', ['--check', probe.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final File reaction = File('${dir.path}/reaction.js');
    await reaction.writeAsString(
      'async function react(post) {\n'
      '${hanimeReactionScript(liked: true)}\n}\n',
    );
    r = await Process.run('node', ['--check', reaction.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  });
}
