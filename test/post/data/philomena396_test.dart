import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§396 Derpibooru video thumbnail is Philomena thumb gif, not frame', () {
    final Post post = PhilomenaPost.fromJson({
      'id': 42,
      'tags': ['safe', 'animated'],
      'representations': {
        'full': 'https://derpicdn.net/img/2026/1/1/42/full.webm',
        'large': 'https://derpicdn.net/img/2026/1/1/42/large.webm',
        'medium': 'https://derpicdn.net/img/2026/1/1/42/medium.webm',
        'small': 'https://derpicdn.net/img/2026/1/1/42/small.webm',
        'thumb': 'https://derpicdn.net/img/2026/1/1/42/thumb.webm',
        'thumb_small': 'https://derpicdn.net/img/2026/1/1/42/thumb_small.webm',
        'thumb_tiny': 'https://derpicdn.net/img/2026/1/1/42/thumb_tiny.webm',
      },
      'width': 1280,
      'height': 720,
      'format': 'webm',
      'mime_type': 'video/webm',
      'created_at': '2026-12-14T00:00:00Z',
    });
    expect(post.file, endsWith('/full.webm'));
    expect(post.sample, 'https://derpicdn.net/img/2026/1/1/42/thumb.gif');
    expect(
      post.preview,
      'https://derpicdn.net/img/2026/1/1/42/thumb_small.gif',
    );
    expect(post.variants?.values.single, endsWith('/full.webm'));
  });

  test('§396 image posts keep medium sample and thumb preview', () {
    final Post post = PhilomenaPost.fromJson({
      'id': 43,
      'tags': ['safe'],
      'representations': {
        'full': 'https://derpicdn.net/img/2026/1/1/43/full.png',
        'medium': 'https://derpicdn.net/img/2026/1/1/43/medium.png',
        'thumb': 'https://derpicdn.net/img/2026/1/1/43/thumb.png',
      },
      'width': 100,
      'height': 100,
      'format': 'png',
      'mime_type': 'image/png',
      'created_at': '2026-12-14T00:00:00Z',
    });
    expect(post.sample, endsWith('/medium.png'));
    expect(post.preview, endsWith('/thumb.png'));
  });
}
