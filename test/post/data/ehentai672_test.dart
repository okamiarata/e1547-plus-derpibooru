import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §672 EH detail: sharp page but metadata skeleton
/// forever (Okami 2026-12-17). EH/EX now counts as a
/// partial-detail host, so useGet fetches the full post
/// (metadata/tags/author/pool + full page) or errors with
/// Retry instead of serving the cached pool thumb.
void main() {
  EhentaiGallery gallery() => EhentaiGallery(
    host: 'https://e-hentai.org',
    gid: 4319496,
    token: 'testtoken',
    title: 'Pool',
    category: 'doujinshi',
    thumb: 'https://ehgt.org/cover.jpg',
    uploader: 'artist',
    posted: DateTime.utc(2026),
    fileCount: 3,
    ratingValue: 4,
    tags: const {
      'artist': ['artist'],
    },
    expunged: false,
  );

  test('pool thumb is partial, full page post is not', () {
    final Post thumb = gallery().toPost(
      page: 1,
      thumbUrl: 'https://ehgt.org/s.jpg',
    );
    expect(isEhentaiPartialPost(thumb), isTrue);
    final Post full = gallery().toPost(
      page: 1,
      thumbUrl: 'https://ehgt.org/s.jpg',
      fullUrl: 'https://hath.network/full1.jpg',
    );
    expect(isEhentaiPartialPost(full), isFalse);
    expect(full.file, 'https://hath.network/full1.jpg');
    expect(full.tags['artist'], ['artist']);
    expect(full.uploaderName, 'artist');
  });
}
