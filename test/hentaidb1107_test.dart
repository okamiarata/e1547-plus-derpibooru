import 'package:e1547/post/data/hentaidb.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

Post post({required int id, required String source}) => Post(
  id: id,
  file: source,
  sample: null,
  preview: null,
  width: 0,
  height: 0,
  ext: 'mp4',
  size: 0,
  variants: null,
  tags: const {},
  uploaderId: 0,
  uploaderName: null,
  createdAt: DateTime.fromMillisecondsSinceEpoch(0),
  updatedAt: null,
  score: 0,
  vote: null,
  isDeleted: false,
  rating: Rating.e,
  favCount: 0,
  isFavorited: false,
  commentCount: 0,
  description: '',
  sources: [source],
  pools: null,
  relationships: const Relationships(
    parentId: null,
    hasChildren: false,
    hasActiveChildren: false,
    children: [],
  ),
);

void main() {
  test('§1107 Streaming episode synthetic post is never a partial book', () {
    // Okami 2026-12-27 02:30 CST: episode detail
    // answered «That HentaiDB book is not loaded yet».
    for (final String path in ['/watch/L8uptl8A', '/r34/xyz', '/3d/qwe']) {
      expect(
        isHentaiDbPartialPost(
          post(id: -42, source: 'https://hentaidb.xyz$path'),
        ),
        isFalse,
        reason: path,
      );
      // Even a positive-id video-face post stays out of
      // the Manga book loader: faces never mix.
      expect(
        isHentaiDbPartialPost(post(id: 42, source: 'https://hentaidb.xyz$path')),
        isFalse,
        reason: path,
      );
    }
  });

  test('§1107 Manga listing book card stays partial (§1072)', () {
    expect(
      isHentaiDbPartialPost(
        post(id: 42, source: 'https://hentaidb.xyz/comics/rsFYHvKU'),
      ),
      isTrue,
    );
  });
}
