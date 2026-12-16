import 'package:e1547/post/post.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §507: Downloads video/song opens the Gallery viewer
/// first with metadata, never the bare fullscreen media
/// viewer. These cover the two rebuild paths: a downloaded
/// post row and a Music/Video row whose Playlist item is
/// gone.
void main() {
  test('§507 downloaded video post rebuilds a Gallery post', () {
    final Post? post = downloadGalleryPost(
      const StudioDownload(
        id: 9,
        category: DownloadCategory.posts,
        title: 'artist - 123.webm',
        source: 'e621.net',
        url: 'https://cdn.example/123.webm',
        filePath: '/downloads/123.webm',
        metadata: {
          'post_id': 123,
          'post_url': 'https://e621.net/posts/123',
          'ext': 'webm',
          'width': 1280,
          'height': 720,
          'rating': 'q',
          'score': 42,
          'fav_count': 7,
          'uploader': 'artist',
          'description': 'Stored description.',
          'image_url': 'https://cdn.example/123.jpg',
          'sources': ['https://artist.example/123'],
          'tags': {'artist': 'artist', 'general': 'wolf, animated'},
        },
        nsfw: true,
      ),
    );
    expect(post, isNotNull);
    expect(post!.type, PostType.video);
    // Local file plays offline, not the remote URL.
    expect(post.file, '/downloads/123.webm');
    expect(post.description, 'Stored description.');
    expect(post.uploaderName, 'artist');
    expect(post.tags['general'], ['wolf', 'animated']);
    expect(post.tags['artist'], ['artist']);
    expect(post.rating, Rating.q);
    expect(post.score, 42);
    expect(post.sources.first, 'https://e621.net/posts/123');
    // §509: original Gallery identity kept, file local.
    expect(post.id, 123);
    expect(
      downloadOriginalHost(
        const StudioDownload(
          category: DownloadCategory.posts,
          title: 'x',
          source: 'e621.net',
          metadata: {'post_url': 'https://e621.net/posts/123'},
        ),
      ),
      'e621.net',
    );
  });

  test('§507 downloaded song and image also rebuild, PDF does not', () {
    final Post? song = downloadGalleryPost(
      const StudioDownload(
        category: DownloadCategory.posts,
        title: 'song.opus',
        filePath: 'content://downloads/song.opus',
        metadata: {'ext': 'opus', 'uploader': 'singer'},
      ),
    );
    expect(song?.type, PostType.audio);
    expect(song?.file, 'content://downloads/song.opus');
    expect(song?.tags['artist'], ['singer']);

    final Post? image = downloadGalleryPost(
      const StudioDownload(
        category: DownloadCategory.posts,
        title: 'pic.png',
        filePath: '/downloads/pic.png',
        metadata: {'ext': 'png'},
      ),
    );
    expect(image?.type, PostType.image);

    expect(
      downloadGalleryPost(
        const StudioDownload(
          category: DownloadCategory.posts,
          title: 'book.pdf',
          filePath: '/downloads/book.pdf',
          metadata: {'ext': 'pdf'},
        ),
      ),
      isNull,
    );
    expect(
      downloadGalleryPost(
        const StudioDownload(
          category: DownloadCategory.posts,
          title: 'queued.webm',
          metadata: {'ext': 'webm', 'status': 'queued'},
        ),
      ),
      isNull,
    );
  });

  test('§507 Music/Video row without item rebuilds from metadata', () {
    final PlaylistItem? item = downloadedMediaPlaylistItem(
      const StudioDownload(
        category: DownloadCategory.musicVideo,
        title: 'Clip title',
        source: 'derpibooru.org',
        url: 'https://derpibooru.org/images/55',
        metadata: {
          'media_kind': 'video',
          'source_kind': 'gallery',
          'artist': 'animator',
          'post_id': 55,
          'direct_url': 'https://cdn.example/55.webm',
          'image_url': 'https://cdn.example/55.jpg',
          'tags': 'pony, animated',
        },
      ),
    );
    expect(item, isNotNull);
    expect(item!.isVideo, isTrue);
    expect(item.artist, 'animator');
    expect(item.sourcePostId, 55);
    // Direct media plays, never the post page.
    expect(item.playableUrl, 'https://cdn.example/55.webm');
    expect(item.url, 'https://derpibooru.org/images/55');
    expect(item.thumbnailUrl, 'https://cdn.example/55.jpg');
    expect(item.tags, containsAll(['downloaded', 'pony', 'animated']));
  });
}
