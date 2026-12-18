import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §668 Downloads blink: Derpibooru #3949871 and Random
/// Fursuit webp painted error triangle, blinked, then a
/// small remote thumbnail. Cause: SAF rows record
/// file_path as the bare file name + file_dir content://
/// folder; the bare name was treated as file/URL and
/// every tier fell back to the remote thumbnail.
void main() {
  const StudioDownload safRow = StudioDownload(
    id: 668,
    category: DownloadCategory.posts,
    title: '3949871.png',
    source: 'derpibooru.org',
    url: 'https://derpicdn.net/img/3949871.png',
    filePath: '3949871.png',
    metadata: {
      'post_id': 3949871,
      'post_url': 'https://derpibooru.org/images/3949871',
      'ext': 'png',
      'width': 320,
      'height': 180,
      'score': 101,
      'artist': 'pyropk',
      'image_url': 'https://derpicdn.net/img/thumb_small.png',
      'sample_url': 'https://derpicdn.net/img/thumb_medium.png',
      'file_name': '3949871.png',
      'file_dir':
          'content://com.android.externalstorage.documents/tree/primary%3APictures',
      'own_file': true,
      'tags': {'artist': 'pyropk', 'editor': 'spookitty'},
    },
  );

  test('§668 bare SAF name is never the post file', () {
    expect(safRow.expectsSafFile, isTrue);
    final Post? post = downloadGalleryPost(safRow);
    expect(post, isNotNull);
    expect(post!.file, isNot('3949871.png'));
    expect(post.file, 'https://derpicdn.net/img/3949871.png');
    expect(post.tags['artist'], ['pyropk']);
    expect(post.score, 101);
  });

  test('§668 resolved SAF child paints every tier local', () {
    const String child =
        'content://com.android.externalstorage.documents/tree/primary%3APictures/document/primary%3APictures%2F3949871.png';
    final Post? post = downloadGalleryPost(safRow.copyWith(filePath: child));
    expect(post!.file, child);
    expect(post.sample, child);
    expect(post.preview, child);
    expect(postImageIsSafContent(post.sample), isTrue);
  });

  test('§668 Random Fursuit webp SAF row resolves the same', () {
    const StudioDownload row = StudioDownload(
      category: DownloadCategory.posts,
      title: 'furryapi-fursuit-photo.webp',
      source: 'api.furry.ist',
      url: 'https://api.furry.ist/photo.webp',
      filePath: 'furryapi-fursuit-photo.webp',
      metadata: {
        'ext': 'webp',
        'image_url': 'https://api.furry.ist/photo.webp',
        'direct_url': 'https://api.furry.ist/photo.webp',
        'file_name': 'furryapi-fursuit-photo.webp',
        'file_dir': 'content://docs/tree/primary%3APictures',
        'own_file': true,
      },
    );
    expect(row.expectsSafFile, isTrue);
    final Post? post = downloadGalleryPost(
      row.copyWith(filePath: 'content://docs/document/photo.webp'),
    );
    expect(post!.sample, 'content://docs/document/photo.webp');
    expect(post.preview, 'content://docs/document/photo.webp');
  });

  test('§668 music/video bare SAF name never plays as path', () {
    const StudioDownload row = StudioDownload(
      category: DownloadCategory.musicVideo,
      title: 'song.mp3',
      filePath: 'song.mp3',
      metadata: {
        'ext': 'mp3',
        'direct_url': 'https://example/song.mp3',
        'file_name': 'song.mp3',
        'file_dir': 'content://docs/tree/primary%3AMusic',
      },
    );
    final item = downloadedMediaPlaylistItem(row);
    expect(item!.filePath, 'https://example/song.mp3');
    final resolved = downloadedMediaPlaylistItem(
      row.copyWith(filePath: 'content://docs/document/song.mp3'),
    );
    expect(resolved!.filePath, 'content://docs/document/song.mp3');
  });

  testWidgets('§668 SAF thumbnail placeholder, no remote blink', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 200,
            height: 200,
            child: DownloadThumbnail(download: safRow),
          ),
        ),
      ),
    );
    await tester.pump();
    // While the SAF child resolves: stable placeholder,
    // never the remote thumbnail / error triangle.
    expect(find.byType(Image), findsNothing);
  });

  test('§668 source guards: resolve-first + stable local paint', () {
    final String data = File('lib/studio/data/task5.dart').readAsStringSync();
    expect(data, contains('resolveDownloadLocalFile'));
    expect(data, contains('SafUtil().child(dir, [name])'));
    final String widget = File(
      'lib/studio/widget/task5.dart',
    ).readAsStringSync();
    expect(widget, contains('downloadWithResolvedLocalFile(raw)'));
    expect(widget, contains('d.expectsSafFile'));
    final String image = File(
      'lib/post/widget/shared/image.dart',
    ).readAsStringSync();
    expect(image, contains('gaplessPlayback: true'));
    expect(image, contains('_safImageBytesResolved'));
    final String controller = File(
      'lib/task/data/controller.dart',
    ).readAsStringSync();
    expect(controller, contains('safChild'));
  });
}
