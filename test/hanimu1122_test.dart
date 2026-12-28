import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1122 Hanimu Streaming detail answered with the
/// Manga loader (Okami 2026-12-28 00:32 CST phone,
/// episode playing in the bar, detail «That Hanimu
/// manga is not loaded yet»): the synthetic playlist
/// post of a Streaming episode/series was marked a
/// Manga partial, so its detail fetched by id from
/// the Manga registry, which knows no such id. Only
/// a Manga card is partial; the faces never mix.
Post _post({required int id, required String source}) => Post(
  id: id,
  file: source,
  sample: null,
  preview: null,
  width: 400,
  height: 400,
  ext: 'mp4',
  size: 0,
  variants: null,
  tags: const {
    'general': ['streaming', 'video'],
  },
  uploaderId: 0,
  uploaderName: 'Antechinus',
  createdAt: DateTime.fromMillisecondsSinceEpoch(0),
  updatedAt: null,
  score: 0,
  vote: null,
  isDeleted: false,
  rating: Rating.e,
  favCount: 0,
  isFavorited: false,
  commentCount: 0,
  description: 'Sakura Saku Chiru Hanabira 1',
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
  test('§1122 Streaming episode/series never Manga partial', () {
    // Synthetic playlist post: negative id, official
    // embed source, no children.
    expect(
      isHanimuPartialPost(
        _post(id: -42, source: 'https://hanimu.tv/embed/sakura-1?controls=0'),
      ),
      isFalse,
    );
    // Series folder synthetic post.
    expect(
      isHanimuPartialPost(
        _post(id: -43, source: 'fluffy-hanimu://series/sakura'),
      ),
      isFalse,
    );
    // Positive id but a video-face canonical source.
    expect(
      isHanimuPartialPost(
        _post(id: 424242, source: 'https://hanimu.tv/hentai/sakura-1'),
      ),
      isFalse,
    );
  });

  test('§1122 Manga card still partial, cold source too', () {
    final List<Post> cards = parseHanimuMangaList({
      'total': 1,
      'rows': [
        {'k': 'cold1122aa', 's': 'obra', 't': 'Obra', 'a': 'Artista'},
      ],
    });
    expect(isHanimuPartialPost(cards.single), isTrue);
    // Cold reconstruction (Status/Downloads) keeps the
    // canonical /manga/ source and stays partial.
    expect(
      isHanimuPartialPost(
        _post(id: 987654, source: 'https://hanimu.tv/manga/obra'),
      ),
      isTrue,
    );
  });
}
