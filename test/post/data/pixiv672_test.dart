import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §672: Pixiv Home All bugged (Okami 2026-12-17): novels
/// carried 0x0, masonry AspectRatio got NaN, one half-width
/// column + black right side + no pagination trigger.
void main() {
  Post post({int width = 0, int height = 0, String ext = 'jpg'}) => Post(
    id: 1,
    file: null,
    sample: null,
    preview: null,
    width: width,
    height: height,
    ext: ext,
    size: 0,
    variants: null,
    tags: const {'general': []},
    uploaderId: 0,
    uploaderName: null,
    createdAt: DateTime.utc(2026),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.s,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: '',
    sources: const [],
    pools: null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );

  test('unknown dimensions get finite standard tile aspect', () {
    expect(post().gridAspectRatio, 1 / 1.2);
    expect(post().gridAspectRatio.isFinite, isTrue);
    expect(post(width: 1000).gridAspectRatio, 1 / 1.2);
  });

  test('real aspect kept, extremes clamp', () {
    expect(
      post(width: 1200, height: 900).gridAspectRatio,
      closeTo(4 / 3, 1e-9),
    );
    expect(post(width: 100, height: 4000).gridAspectRatio, 0.45);
    expect(post(width: 4000, height: 100).gridAspectRatio, 2.2);
  });

  test('Pixiv novels carry placeholder portrait dims', () {
    final List<Post> novels = pixivNovelsFromSearch({
      'body': {
        'novel': {
          'data': [
            {
              'id': 42,
              'title': 'Novel',
              'userId': 7,
              'userName': 'author',
              'xRestrict': 0,
            },
          ],
        },
      },
    });
    expect(novels, hasLength(1));
    expect(novels.single.width, greaterThan(0));
    expect(novels.single.height, greaterThan(novels.single.width));
    expect(novels.single.gridAspectRatio.isFinite, isTrue);
  });

  test('All never mixes Video, other chips exact', () {
    final Post image = post(width: 10, height: 10);
    final Post ugoira = post(width: 10, height: 10, ext: 'ugoira');
    final Post novel = post(ext: 'txt');
    expect(postVisibleInGallery(image, GalleryContentType.all), isTrue);
    expect(postVisibleInGallery(novel, GalleryContentType.all), isTrue);
    expect(postVisibleInGallery(ugoira, GalleryContentType.all), isFalse);
    expect(postVisibleInGallery(ugoira, GalleryContentType.video), isTrue);
    expect(postVisibleInGallery(image, GalleryContentType.video), isFalse);
  });

  test('grid density at least two columns on phone width', () {
    expect(tileCrossAxisCount(356, 200), 2);
    expect(tileCrossAxisCount(356, 400), 2);
    expect(tileCrossAxisCount(800, 200), 4);
    expect(tileCrossAxisCount(240, 200), 1);
  });

  test('auto-fetch keeps paging a filtered-short page', () {
    expect(
      shouldAutoFetchNextPostPage(
        visibleCount: 4,
        lastPageVisibleCount: 4,
        hasNextPage: true,
        isLoading: false,
        hasError: false,
      ),
      isTrue,
    );
    expect(
      shouldAutoFetchNextPostPage(
        visibleCount: 60,
        lastPageVisibleCount: 0,
        hasNextPage: true,
        isLoading: false,
        hasError: false,
      ),
      isTrue,
    );
    expect(
      shouldAutoFetchNextPostPage(
        visibleCount: 60,
        lastPageVisibleCount: 60,
        hasNextPage: false,
        isLoading: false,
        hasError: false,
      ),
      isFalse,
    );
  });
}
