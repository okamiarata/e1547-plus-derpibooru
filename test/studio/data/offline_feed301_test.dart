import 'dart:convert';
import 'dart:typed_data';

import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §301: a downloaded feed article reads offline complete —
/// full body, images inlined as data URIs, cover included;
/// a title-only stub is detected so it can be repaired.
void main() {
  final Uint8List jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2]);
  final Uint8List png = Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    3,
  ]);

  test('inlines remote and relative images, keeps failures counted', () async {
    final OfflineFeedSnapshot snapshot = await buildOfflineFeedSnapshot(
      '<p>Text</p><p><img src="https://cdn.example.com/a.jpg" '
      'srcset="https://cdn.example.com/a-small.jpg 320w"></p>'
      '<p><img src="/img/b.png"></p>'
      '<p><img src="https://cdn.example.com/gone.jpg"></p>',
      baseUrl: 'https://www.fanbox.cc/@creator/posts/123',
      fetcher: (uri) async {
        if (uri.path.endsWith('a.jpg')) {
          return (bytes: jpeg, contentType: 'image/jpeg');
        }
        if (uri.path.endsWith('b.png')) {
          return (bytes: png, contentType: null);
        }
        return null;
      },
    );
    expect(snapshot.inlinedImages, 2);
    expect(snapshot.failedImages, 1);
    expect(
      snapshot.html,
      contains('data:image/jpeg;base64,${base64Encode(jpeg)}'),
    );
    expect(
      snapshot.html,
      contains('data:image/png;base64,${base64Encode(png)}'),
    );
    expect(snapshot.html, isNot(contains('srcset')));
    // The failed image keeps its remote URL (online-only),
    // never a broken placeholder.
    expect(snapshot.html, contains('https://cdn.example.com/gone.jpg'));
  });

  test('prepends the cover when the body does not carry it', () async {
    final OfflineFeedSnapshot snapshot = await buildOfflineFeedSnapshot(
      '<p>${'Body text. ' * 30}</p>',
      baseUrl: 'https://example.com/post',
      coverUrl: 'https://cdn.example.com/cover.jpg',
      fetcher: (uri) async => (bytes: jpeg, contentType: 'image/jpeg'),
    );
    expect(snapshot.inlinedImages, 1);
    expect(snapshot.html, startsWith('<p><img src="data:image/jpeg'));
  });

  test('detects the incomplete stub shape', () {
    expect(offlineSnapshotIsIncomplete(null), isTrue);
    expect(offlineSnapshotIsIncomplete(''), isTrue);
    expect(offlineSnapshotIsIncomplete('<p></p>', title: ''), isTrue);
    expect(offlineSnapshotIsIncomplete('<p>Short.</p>'), isTrue);
    expect(
      offlineSnapshotIsIncomplete(
        '<p>${'Real body. ' * 30}</p><p><img src="data:image/jpeg;base64,x"></p>',
        title: 'Title',
      ),
      isFalse,
    );
    // A short post with an image is a real post, not a stub.
    expect(
      offlineSnapshotIsIncomplete(
        '<p>Hi</p><img src="data:image/png;base64,x">',
      ),
      isFalse,
    );
  });
}
