import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> e621Json({
  String? file = 'https://static1.e621.net/data/ab/cd/abcdef0123456789.png',
  String? sampleJpg,
  String? sampleWebp,
  String? previewJpg,
  String? previewWebp,
  bool hasSample = true,
}) => {
  'id': 6931045,
  'files': {
    'original': {'url': file, 'width': 1000, 'height': 800},
    'sample': {'jpg': sampleJpg, 'webp': sampleWebp},
    'preview': {'jpg': previewJpg, 'webp': previewWebp},
    'meta': {
      'md5': 'abcdef0123456789abcdef0123456789',
      'has_sample': hasSample,
      'ext': 'png',
      'size': 123456,
    },
    'video': <String, dynamic>{},
  },
  'tags': {
    'general': ['oc'],
    'artist': ['killabl00dzer0'],
  },
  'uploader_id': 2367982,
  'uploader_name': 'killabl00dzer0',
  'created_at': '2026-01-01T00:00:00.000-05:00',
  'updated_at': '2026-01-01T00:00:00.000-05:00',
  'stats': {
    'score': {'total': 26},
    'vote': null,
    'fav_count': 36,
    'is_favorited': false,
    'comment_count': 0,
  },
  'flags': {'deleted': false},
  'rating': 's',
  'description': 'hehe',
  'sources': <String>[],
  'pools': <int>[],
  'relationships': {'parent_id': null, 'children': <int>[]},
  'has': {'children': false, 'active_children': false, 'sample': hasSample},
};

void main() {
  test('§499 webp preview/sample used when jpg is null', () {
    final Post post = E621Post.fromJson(
      e621Json(
        sampleWebp: 'https://static1.e621.net/data/sample/ab/cd/x.webp',
        previewWebp: 'https://static1.e621.net/data/preview/ab/cd/x.webp',
      ),
    );
    expect(post.sample, contains('.webp'));
    expect(post.preview, contains('.webp'));
  });

  test('§499 missing preview/sample derived from md5 when file present', () {
    final Post post = E621Post.fromJson(e621Json());
    expect(
      post.preview,
      'https://static1.e621.net/data/preview/ab/cd/abcdef0123456789abcdef0123456789.jpg',
    );
    expect(
      post.sample,
      'https://static1.e621.net/data/sample/ab/cd/abcdef0123456789abcdef0123456789.jpg',
    );
  });

  test('§658 e926 missing preview/sample derived on e926 CDN', () {
    final Post post = E621Post.fromJson(
      e621Json(
        file: 'https://static1.e926.net/data/ab/cd/abcdef0123456789.png',
      ),
    );
    expect(post.preview, startsWith('https://static1.e926.net/data/preview/'));
    expect(post.sample, startsWith('https://static1.e926.net/data/sample/'));
  });

  test('§499 hidden file (all urls null) is not reconstructed', () {
    final Post post = E621Post.fromJson(e621Json(file: null));
    expect(post.file, isNull);
    expect(post.sample, isNull);
    expect(post.preview, isNull);
  });

  test('§499 no sample stays null, preview still derived', () {
    final Post post = E621Post.fromJson(e621Json(hasSample: false));
    expect(post.sample, isNull);
    expect(post.preview, isNotNull);
  });
}
