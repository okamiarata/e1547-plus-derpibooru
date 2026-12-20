import 'dart:convert';
import 'dart:io';

import 'package:e1547/shared/data/file_listing.dart';
import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §754 (Okami 2026-12-19 23:22 CST): a Nextcloud mp4
/// failed with "Video did not play / No frame or sound"
/// and the Artist showed the raw DAV route
/// remote.php/dav/files/admin/Videos.
void main() {
  test('§754 Artist is the folder, never the raw DAV route', () {
    expect(
      cleanFileParentDisplay('remote.php/dav/files/admin/Videos'),
      'Videos',
    );
    expect(
      cleanFileParentDisplay('remote.php/dav/files/admin/Videos/Pony'),
      'Videos / Pony',
    );
    expect(cleanFileParentDisplay('remote.php/dav/files/admin'), '');
    expect(cleanFileParentDisplay('remote.php/webdav/Music'), 'Music');
    expect(cleanFileParentDisplay('Furry/Books'), 'Furry / Books');

    final List<StreamingEntry> entries = parseWebDavListing(
      '<?xml version="1.0"?>'
          '<d:multistatus xmlns:d="DAV:"><d:response>'
          '<d:href>/remote.php/dav/files/admin/Videos/movie.mp4</d:href>'
          '<d:propstat><d:prop><d:resourcetype/></d:prop></d:propstat>'
          '</d:response></d:multistatus>',
      'https://cloud.example.com/remote.php/dav/files/admin/Videos/',
      const StreamingSource(
        name: 'Nextcloud',
        kind: StreamingSourceKind.nextcloud,
        baseUrl: 'https://cloud.example.com/remote.php/dav/files/admin/',
        username: 'admin',
        secret: 'app pass',
      ),
    );
    final StreamingEntry entry = entries.single;
    expect(entry.author, 'Videos');
    expect(entry.author, isNot(contains('remote.php')));
    // Auth still rides as a Basic header to its own host;
    // the requested URL and cache key carry no secret.
    expect(
      mediaHttpHeaders(entry.url)?['Authorization'],
      'Basic ${base64Encode(utf8.encode('admin:app pass'))}',
    );
    expect(resolveMediaUrl(entry.url), isNot(contains('app')));
    expect(mediaCacheKeyForUrl(entry.url), isNot(contains('app')));
  });

  test('§754 watchdog waits while buffering, retry is software', () {
    final String player = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(player, contains('state.buffering && _watchdogExtensions < 5'));
    expect(player, contains("if (_softwareDecodeRetry) {"));
    expect(player, contains("await native.setProperty('hwdec', 'no');"));
    // Credentials never reach logs or error strings.
    expect(player, contains('mediaUrlWithoutUserInfo(key)'));
    expect(player, isNot(contains("'video': key")));
    expect(player, isNot(contains('Timed out loading \$media')));
  });
}
