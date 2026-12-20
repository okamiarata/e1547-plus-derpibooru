import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/posts.dart';

/// §712: scrolling the Rule34/Kurosearch Video grid
/// stuttered (Okami, 2026-12-19). A video tile stacked
/// its thumbnail under the sample tier — two downloads
/// and decodes per tile — and where the sample is the
/// media file itself, the image cache downloaded the
/// whole video just to fail decoding it.
void main() {
  test('paintable image URLs exclude media files, keep thumbs', () {
    expect(mediaUrlIsPaintableImage('https://x/thumb.jpg'), isTrue);
    expect(mediaUrlIsPaintableImage('https://x/anim.gif'), isTrue);
    // Extensionless/signed thumbnails stay paintable.
    expect(mediaUrlIsPaintableImage('https://x/thumb?sig=1'), isTrue);
    expect(mediaUrlIsPaintableImage('https://x/movie.mp4'), isFalse);
    expect(mediaUrlIsPaintableImage('https://x/movie.webm?v=2'), isFalse);
    expect(mediaUrlIsPaintableImage('https://x/song.mp3'), isFalse);
    expect(mediaUrlIsPaintableImage(null), isFalse);
  });

  test('display URL never hands a media file to the painter', () {
    // Rule34 video whose sample is the mp4 itself.
    final Post video = samplePost(
      ext: 'mp4',
      file: 'https://us.rule34.xxx/images/1/abc.mp4',
      sample: 'https://us.rule34.xxx/images/1/abc.mp4',
      preview: 'https://us.rule34.xxx/thumbnails/1/thumbnail_abc.jpg',
    );
    for (final PostImageSize size in PostImageSize.values) {
      expect(
        postImageDisplayUrl(video, size),
        'https://us.rule34.xxx/thumbnails/1/thumbnail_abc.jpg',
        reason: '$size must paint the thumbnail, not the mp4',
      );
    }
    // No paintable tier at all: honest icon, no download.
    final Post bare = samplePost(
      ext: 'mp4',
      file: 'https://x/abc.mp4',
      sample: 'https://x/abc.mp4',
      preview: 'https://x/abc.mp4',
    );
    expect(postImageDisplayUrl(bare, PostImageSize.sample), isNull);
  });

  test('image posts keep their tiers untouched', () {
    final Post image = samplePost(
      file: 'https://x/full.jpg',
      sample: 'https://x/sample.jpg',
      preview: 'https://x/preview.jpg',
    );
    expect(
      postImageDisplayUrl(image, PostImageSize.file),
      'https://x/full.jpg',
    );
    expect(
      postImageDisplayUrl(image, PostImageSize.sample),
      'https://x/sample.jpg',
    );
    expect(
      postImageDisplayUrl(image, PostImageSize.preview),
      'https://x/preview.jpg',
    );
  });

  test('video tile paints one tier: still sample, else thumbnail', () {
    // Sample is a real still: paint it alone.
    expect(
      postTileImageSize(
        samplePost(
          ext: 'mp4',
          file: 'https://x/abc.mp4',
          sample: 'https://x/sample_abc.jpg',
          preview: 'https://x/thumbnail_abc.jpg',
        ),
      ),
      PostImageSize.sample,
    );
    // Sample is the media file: thumbnail alone.
    expect(
      postTileImageSize(
        samplePost(
          ext: 'mp4',
          file: 'https://x/abc.mp4',
          sample: 'https://x/abc.mp4',
          preview: 'https://x/thumbnail_abc.jpg',
        ),
      ),
      PostImageSize.preview,
    );
    // Image tile keeps the sharp sample (§145).
    expect(
      postTileImageSize(
        samplePost(
          file: 'https://x/full.jpg',
          sample: 'https://x/sample.jpg',
          preview: 'https://x/preview.jpg',
        ),
      ),
      PostImageSize.sample,
    );
    expect(
      postTileImageSize(samplePost(preview: 'https://x/preview.jpg')),
      PostImageSize.preview,
    );
  });
}
