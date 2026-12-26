import 'dart:convert';
import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1023 Downloads abrir imagen negro (Okami 2026-12-25
/// Android, Downloads Posts): the grid tile painted, the
/// opened viewer was black. The local/SAF image was
/// infinity-sized inside the detail list's unbounded
/// height and collapsed; bounded tiles never hit it.
void main() {
  testWidgets('§1023 local download image paints in unbounded list', (
    tester,
  ) async {
    final Directory dir = Directory.systemTemp.createTempSync('dl1023');
    addTearDown(() => dir.delete(recursive: true));
    final File file = File('${dir.path}/6933404.jpg');
    file.writeAsBytesSync(
      base64Decode(
        '/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////2wBDAf//////////////////////////////////////////////////////////////////////////////////////wAARCAAQABADAREAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AvwH/2Q==',
      ),
    );
    final StudioDownload row = StudioDownload(
      id: 1023,
      category: DownloadCategory.posts,
      title: '6933404.jpg',
      source: 'e621.net',
      url: 'https://e621.net/posts/6933404',
      filePath: file.path,
      metadata: const {
        'post_id': 6933404,
        'ext': 'jpg',
        'width': 400,
        'height': 200,
      },
    );
    final Post? post = downloadGalleryPost(row);
    expect(post, isNotNull);
    expect(post!.file, file.path);
    expect(post.sample, file.path);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              PostImageWidget(
                post: post,
                size: PostImageSize.sample,
                fit: BoxFit.contain,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    final Size size = tester.getSize(find.byType(Image));
    expect(size.width, greaterThan(0));
    expect(size.height, closeTo(size.width / 2, 1));
  });

  test('§1023 SAF download tiers stay local, log leg named', () {
    const String child =
        'content://com.android.externalstorage.documents/tree/primary%3APictures/document/primary%3APictures%2F6933404.jpg';
    const StudioDownload row = StudioDownload(
      category: DownloadCategory.posts,
      title: '6933404.jpg',
      source: 'e621.net',
      url: 'https://e621.net/posts/6933404',
      filePath: child,
      metadata: {'post_id': 6933404, 'ext': 'jpg', 'width': 400, 'height': 200},
    );
    final Post? post = downloadGalleryPost(row);
    expect(post!.file, child);
    expect(post.sample, child);
    expect(post.preview, child);
    final String widget = File(
      'lib/studio/widget/task5.dart',
    ).readAsStringSync();
    expect(widget, contains('DownloadsOpen leg outcome='));
    final String image = File(
      'lib/post/widget/shared/image.dart',
    ).readAsStringSync();
    expect(image, contains('constraints.hasBoundedHeight'));
    expect(image, contains('width / widget.post.safeAspectRatio'));
  });
}
