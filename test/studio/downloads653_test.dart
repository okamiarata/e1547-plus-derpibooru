import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §653 Downloads: Derpibooru #3949870 reopened small/low,
/// lost uploader PonyPowered (artist:pyropk) and changed
/// like. Local complete file + stable original metadata.
void main() {
  test(
    '§653 image download uses local file every tier, stable metadata',
    () async {
      final Directory dir = await Directory.systemTemp.createTemp(
        'downloads653',
      );
      addTearDown(() => dir.delete(recursive: true));
      final File file = File('${dir.path}/3949870.png');
      await file.writeAsBytes(const [1, 2, 3]);
      final Post? post = downloadGalleryPost(
        StudioDownload(
          id: 653,
          category: DownloadCategory.posts,
          title: '3949870.png',
          source: 'derpibooru.org',
          url: 'https://derpicdn.net/img/3949870.png',
          filePath: file.path,
          metadata: const {
            'post_id': 3949870,
            'post_url': 'https://derpibooru.org/images/3949870',
            'ext': 'png',
            'width': 2400,
            'height': 1600,
            'rating': 's',
            'score': 123,
            'fav_count': 45,
            'vote': 1,
            'is_favorited': true,
            'artist': 'pyropk',
            'uploader': 'PonyPowered',
            'description': 'Original description.',
            'image_url': 'https://derpicdn.net/img/thumb_small.png',
            'sample_url': 'https://derpicdn.net/img/thumb_medium.png',
            'tags': {'artist': 'pyropk', 'general': 'pony, safe'},
          },
        ),
      );
      expect(post, isNotNull);
      expect(post!.id, 3949870);
      expect(post.file, file.path);
      expect(post.sample, file.path);
      expect(post.preview, file.path);
      expect(post.width, 2400);
      expect(post.height, 1600);
      expect(post.uploaderName, 'PonyPowered');
      expect(post.tags['artist'], ['pyropk']);
      expect(post.description, 'Original description.');
      expect(post.isFavorited, isTrue);
      expect(post.favCount, 45);
      expect(post.score, 123);
      expect(post.vote, 1);
    },
  );

  test('§653 SAF image/video keep content URI, audio keeps cover', () {
    final Post? image = downloadGalleryPost(
      const StudioDownload(
        category: DownloadCategory.posts,
        title: 'pic.jpg',
        source: 'derpibooru.org',
        filePath: 'content://downloads/pic.jpg',
        metadata: {'ext': 'jpg', 'image_url': 'https://example/thumb.jpg'},
      ),
    );
    expect(image?.file, 'content://downloads/pic.jpg');
    expect(image?.sample, 'content://downloads/pic.jpg');
    expect(image?.preview, 'content://downloads/pic.jpg');
    expect(postImageIsSafContent(image?.sample), isTrue);

    final Post? video = downloadGalleryPost(
      const StudioDownload(
        category: DownloadCategory.posts,
        title: 'clip.webm',
        filePath: 'content://downloads/clip.webm',
        metadata: {'ext': 'webm', 'image_url': 'https://example/cover.jpg'},
      ),
    );
    expect(video?.sample, 'content://downloads/clip.webm');

    final Post? song = downloadGalleryPost(
      const StudioDownload(
        category: DownloadCategory.posts,
        title: 'song.mp3',
        filePath: 'content://downloads/song.mp3',
        metadata: {
          'ext': 'mp3',
          'uploader': 'singer',
          'image_url': 'https://example/cover.jpg',
        },
      ),
    );
    expect(song?.preview, 'https://example/cover.jpg');
    expect(song?.tags['artist'], ['singer']);
    expect(song?.uploaderName, 'singer');
  });
}
