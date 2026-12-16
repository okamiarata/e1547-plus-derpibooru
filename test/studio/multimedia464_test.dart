import 'package:e1547/post/post.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

Post _video(Rating rating) => Post(
  id: 464,
  file: 'https://static1.e621.net/data/sample.webm',
  sample: null,
  preview: null,
  width: 640,
  height: 360,
  ext: 'webm',
  size: 0,
  variants: null,
  tags: const {
    'artist': ['some_artist'],
  },
  uploaderId: 0,
  uploaderName: 'some_artist',
  createdAt: DateTime.fromMillisecondsSinceEpoch(0),
  updatedAt: null,
  score: 0,
  vote: null,
  isDeleted: false,
  rating: rating,
  favCount: 0,
  isFavorited: false,
  commentCount: 0,
  description: '',
  sources: const [],
  pools: const [],
  relationships: const Relationships(
    parentId: null,
    hasChildren: false,
    hasActiveChildren: false,
    children: [],
  ),
);

void main() {
  test('§464 NSFW-off keeps only safe Multimedia video', () {
    bool visible(Rating rating, {required bool hideNsfw}) =>
        multimediaGalleryPostVisible(
          _video(rating),
          music: false,
          hideNsfw: hideNsfw,
          host: 'https://e621.net',
        );

    expect(visible(Rating.s, hideNsfw: true), isTrue);
    expect(visible(Rating.q, hideNsfw: true), isFalse);
    expect(visible(Rating.e, hideNsfw: true), isFalse);
    expect(visible(Rating.e, hideNsfw: false), isTrue);
    // A video never shows in Music.
    expect(
      multimediaGalleryPostVisible(
        _video(Rating.s),
        music: true,
        hideNsfw: false,
        host: 'https://e621.net',
      ),
      isFalse,
    );
  });
}
