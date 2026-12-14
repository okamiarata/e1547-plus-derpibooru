import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';

/// §370 Streaming sources presets, official embeds,
/// WebDAV/FTP parsing, local-only secrets.
void main() {
  test('§370 presets cover own/external/adult/custom', () {
    final Set<String> names = {
      for (final preset in streamingPresets) preset.name,
    };
    expect(
      names,
      containsAll([
        'Jellyfin',
        'Nextcloud',
        'WebDAV',
        'FTP',
        'Picarto',
        'YouTube',
        'Bilibili',
        'Twitch',
        'Vimeo',
        'SoundCloud',
        'Bandcamp',
        'Iwara',
        'Custom Host',
        'Dev Tools source',
      ]),
    );
    expect(streamingPreset(StreamingSourceKind.iwara).nsfw, isTrue);
    expect(
      streamingPreset(StreamingSourceKind.custom).authOptions,
      containsAll(['web', 'api-key', 'pat', 'oauth']),
    );
  });

  test('§370 official embeds and NSFW service detection', () {
    expect(
      streamingResolvedUrl('https://www.youtube.com/watch?v=abc123'),
      'https://www.youtube-nocookie.com/embed/abc123',
    );
    expect(
      streamingResolvedUrl('https://www.bilibili.com/video/BV1xx411c7mD'),
      contains('player.bilibili.com'),
    );
    expect(
      streamingResolvedUrl('https://vimeo.com/12345'),
      'https://player.vimeo.com/video/12345',
    );
    expect(streamingUrlIsNsfwService('https://www.iwara.tv/video/x'), isTrue);
    expect(streamingUrlIsNsfwService('https://youtube.com/watch?v=x'), isFalse);
  });

  test('§370 WebDAV and FTP listings keep folders and media only', () {
    const StreamingSource webdav = StreamingSource(
      name: 'Nextcloud',
      kind: StreamingSourceKind.nextcloud,
      baseUrl: 'https://cloud.example/remote.php/dav/files/me/',
      username: 'me',
      secret: 'app-password',
      authKind: 'pat',
    );
    final List<StreamingEntry> entries = parseWebDavListing(
      '<d:multistatus>'
      '<d:response><d:href>/remote.php/dav/files/me/</d:href>'
      '<d:propstat><d:prop><d:resourcetype><d:collection/>'
      '</d:resourcetype></d:prop></d:propstat></d:response>'
      '<d:response><d:href>/remote.php/dav/files/me/song.opus</d:href>'
      '<d:propstat><d:prop><d:resourcetype/></d:prop></d:propstat>'
      '</d:response>'
      '<d:response><d:href>/remote.php/dav/files/me/readme.txt</d:href>'
      '<d:propstat><d:prop><d:resourcetype/></d:prop></d:propstat>'
      '</d:response></d:multistatus>',
      webdav.baseUrl,
      webdav,
    );
    expect(entries.map((e) => e.title), ['song.opus']);
    expect(entries.single.secretUrl, isTrue);
    expect(entries.single.mediaKind, PlaylistMediaKind.audio);

    const StreamingSource ftp = StreamingSource(
      name: 'FTP',
      kind: StreamingSourceKind.ftp,
      baseUrl: 'ftp://ftp.example/media/',
    );
    final List<StreamingEntry> ftpEntries = parseFtpListing(
      'drwxr-xr-x 2 me me 4096 Jan 1 2026 anime\n'
          '-rw-r--r-- 1 me me 123 Jan 1 2026 clip.mp4\n'
          '-rw-r--r-- 1 me me 123 Jan 1 2026 notes.txt\n',
      ftp,
      '/media/',
    );
    expect(ftpEntries.map((e) => e.title), ['anime', 'clip.mp4']);
    expect(ftpEntries.first.isFolder, isTrue);
  });

  late TestEnvironment env;
  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
  });
  tearDownAll(() => env.dispose());

  test('§370 source persists locally with secret column', () async {
    final StreamingSourcesRepository repository = StreamingSourcesRepository(
      database: env.sqlite,
    );
    final int id = await repository.add(
      const StreamingSource(
        name: 'Home Jellyfin',
        kind: StreamingSourceKind.jellyfin,
        baseUrl: 'https://jellyfin.example',
        username: 'user-id',
        secret: 'local-only-key',
        authKind: 'api-key',
      ),
    );
    final StreamingSource saved = (await repository.all()).singleWhere(
      (source) => source.id == id,
    );
    expect(saved.kind, StreamingSourceKind.jellyfin);
    expect(saved.secret, 'local-only-key');
    await repository.delete(id);
  });
}
