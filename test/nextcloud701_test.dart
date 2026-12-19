import 'dart:convert';
import 'dart:io';

import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/studio/data/playlist.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §701 (Okami 2026-12-18 20:12 CST, §697 phone):
/// a Nextcloud mp4 opened from Streaming showed
/// "Video did not play" in the detail and a LIVE bar
/// with no seek. The file URL carried its WebDAV Basic
/// credential as URL userinfo, which libmpv never turns
/// into an Authorization header (401), and every
/// Streaming item was marked live even when it is a
/// finite file.
void main() {
  const String fileUrl =
      'https://user:app%20pass@cloud.example.com'
      '/remote.php/dav/files/user/Videos/movie%20one.mp4';

  test('§701 WebDAV userinfo becomes a Basic header', () {
    expect(mediaHttpHeaders(fileUrl), {
      'Authorization': 'Basic ${base64Encode(utf8.encode('user:app pass'))}',
    });
    // The requested URL itself carries no credential.
    expect(
      resolveMediaUrl(fileUrl),
      'https://cloud.example.com'
      '/remote.php/dav/files/user/Videos/movie%20one.mp4',
    );
    expect(mediaUrlWithoutUserInfo(fileUrl), resolveMediaUrl(fileUrl));
    // Nor does the cache key persist the secret.
    expect(mediaCacheKeyForUrl(fileUrl), isNot(contains('app')));
    expect(mediaCacheKeyForUrl(fileUrl), resolveMediaUrl(fileUrl));
    // A bare URL gains no invented header; FTP userinfo
    // stays (the FTP player needs it in the URL).
    expect(mediaHttpHeaders('https://cloud.example.com/movie.mp4'), isNull);
    expect(
      resolveMediaUrl('ftp://user:pass@ftp.example.com/movie.mp4'),
      'ftp://user:pass@ftp.example.com/movie.mp4',
    );
    expect(
      mediaHttpHeaders('ftp://user:pass@ftp.example.com/movie.mp4'),
      isNull,
    );
  });

  test('§701 WebDAV listing entry plays as a finite file', () {
    final List<StreamingEntry> entries = parseWebDavListing(
      '<?xml version="1.0"?>'
          '<d:multistatus xmlns:d="DAV:">'
          '<d:response><d:href>/remote.php/dav/files/user/Videos/</d:href>'
          '<d:propstat><d:prop><d:resourcetype><d:collection/>'
          '</d:resourcetype></d:prop></d:propstat></d:response>'
          '<d:response>'
          '<d:href>/remote.php/dav/files/user/Videos/movie%20one.mp4</d:href>'
          '<d:propstat><d:prop><d:resourcetype/></d:prop></d:propstat>'
          '</d:response></d:multistatus>',
      'https://cloud.example.com/remote.php/dav/files/user/Videos/',
      const StreamingSource(
        name: 'Nextcloud',
        kind: StreamingSourceKind.nextcloud,
        baseUrl: 'https://cloud.example.com/remote.php/dav/files/user/',
        username: 'user',
        secret: 'app pass',
      ),
    );
    final StreamingEntry entry = entries.singleWhere((e) => !e.isFolder);
    expect(entry.isLive, isFalse);
    expect(entry.secretUrl, isTrue);
    // The entry URL carries the credential for the
    // header derivation, percent-encoded.
    expect(entry.url, contains('user:app%20pass@cloud.example.com'));
    expect(
      mediaHttpHeaders(entry.url)?['Authorization'],
      'Basic ${base64Encode(utf8.encode('user:app pass'))}',
    );
    expect(resolveMediaUrl(entry.url), isNot(contains('@')));
  });

  PlaylistItem item({
    required PlaylistSourceKind sourceKind,
    required String url,
    List<String> tags = const [],
  }) => PlaylistItem(
    title: 'Item',
    mediaKind: PlaylistMediaKind.video,
    sourceKind: sourceKind,
    url: url,
    tags: tags,
  );

  test('§701 finite Streaming file is not live, streams are', () {
    // Nextcloud/WebDAV/Jellyfin-style finite files.
    expect(
      item(
        sourceKind: PlaylistSourceKind.streaming,
        url: fileUrl,
        tags: const ['streaming'],
      ).isLive,
      isFalse,
    );
    expect(
      item(
        sourceKind: PlaylistSourceKind.streaming,
        url: 'https://cloud.example.com/song.mp3',
        tags: const ['streaming'],
      ).isLive,
      isFalse,
    );
    // Real lives keep LIVE: tag, HLS, extensionless.
    expect(
      item(
        sourceKind: PlaylistSourceKind.streaming,
        url: 'https://player.twitch.tv/?channel=x&parent=net.e1547',
        tags: const ['streaming', 'live'],
      ).isLive,
      isTrue,
    );
    expect(
      item(
        sourceKind: PlaylistSourceKind.streaming,
        url: 'https://example.com/live/index.m3u8',
        tags: const ['streaming'],
      ).isLive,
      isTrue,
    );
    expect(
      item(
        sourceKind: PlaylistSourceKind.streaming,
        url: 'https://example.com/stream',
        tags: const ['streaming'],
      ).isLive,
      isTrue,
    );
    // Radio is always live; a saved finite link is not.
    expect(
      item(
        sourceKind: PlaylistSourceKind.radio,
        url: 'https://example.com/stream.mp3',
      ).isLive,
      isTrue,
    );
    expect(
      item(
        sourceKind: PlaylistSourceKind.link,
        url: 'https://example.com/movie.mp4',
      ).isLive,
      isFalse,
    );
  });

  test('§701 player/bar/detail wiring uses the live flag', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    expect(playlist, isNot(contains('live: item.isRadio || item.isStreaming')));
    expect(playlist, contains('live: item.isLive'));
    expect(playlist, contains('final bool live = item.isLive;'));
    final String actions = File(
      'lib/post/data/actions.dart',
    ).readAsStringSync();
    expect(actions, contains("contains('live')"));
    expect(actions, isNot(contains("contains('streaming')")));
    final String player = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    // Headers from the original URL (userinfo), media
    // opened at the stripped resolved URL.
    expect(player, contains('mediaHttpHeaders(media)'));
    expect(player, contains('Media(resolved'));
  });

  test('§701 Yerf VCL guest: dart:io, no stale cookie/Basic, '
      'non-JSON is honest error never No posts', () {
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    expect(dio, contains('isYerfVclHost(identity.host)'));
    expect(dio, contains('headers.remove(HttpHeaders.cookieHeader)'));
    expect(dio, contains('isNewgroundsHost(identity.host)'));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains("data['items'] is! List"));
    expect(client, contains('(page ?? 1).clamp(1, 1 << 30)'));
  });

  test('§701 folder tree beside tiles + search scope', () {
    final String appbar = File(
      'lib/post/widget/search/appbar.dart',
    ).readAsStringSync();
    expect(appbar, contains('IwiftpFolderButton'));
    expect(
      appbar.indexOf('IwiftpFolderButton'),
      lessThan(appbar.lastIndexOf('GalleryQuiltToggleButton')),
    );
    final String tree = File(
      'lib/shared/widget/file_folder_tree.dart',
    ).readAsStringSync();
    expect(tree, contains('All folders'));
    expect(tree, contains('fetchFileListing'));
    final String streaming = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(streaming, contains('showFileFolderTreeSheet'));
    expect(streaming, contains('This folder'));
    expect(streaming, contains('!isIwiftpHost(_source.baseUrl)'));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    // Folder-only roots (Furry/Pony) walk subfolders.
    expect(client, contains('listings < 16'));
    expect(client, contains("entry.parentPath.startsWith('\$path/')"));
  });

  test('§701 Newgrounds session check + Pawchive placeholder', () {
    final String cookie = File(
      'lib/account/widget/cookie.dart',
    ).readAsStringSync();
    expect(cookie, contains('isNewgroundsHost(host)'));
    expect(cookie, contains('isPawpalzHost(host)'));
    final String image = File(
      'lib/post/widget/shared/image.dart',
    ).readAsStringSync();
    expect(image, contains('isPawchiveHost(url)'));
    expect(image, contains('surfaceContainerHighest'));
    expect(image, contains('pawchive ? Duration.zero : fades'));
  });
}
