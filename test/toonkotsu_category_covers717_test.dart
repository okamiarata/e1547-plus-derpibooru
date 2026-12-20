import 'package:e1547/post/data/post.dart';
import 'package:e1547/post/data/toonkotsu.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Post manga(
    String code,
    String title, {
    required String updatedAt,
    List<String> tagNames = const ['Action'],
    String? cover = 'cover.jpg',
  }) => toonkotsuPostFromSeries({
    'id': code,
    'title': title,
    if (cover != null) 'cover': cover,
    'updatedAt': updatedAt,
    'tagNames': tagNames,
  })!;

  test('§717 cover comes from the most recent manga, not browse order', () {
    // Browse order is follows: the first row can be
    // the most followed and months stale.
    final Post popular = manga(
      'wpopular1',
      'Popular Old',
      updatedAt: '2026-08-06T10:22:12Z',
      cover: 'popular.jpg',
    );
    final Post recent = manga(
      'wrecent01',
      'Recent One',
      updatedAt: '2026-12-18T12:40:44Z',
      cover: 'recent.jpg',
    );
    final Post middle = manga(
      'wmiddle01',
      'Middle One',
      updatedAt: '2026-12-01T15:21:03Z',
      cover: 'middle.jpg',
    );
    final ToonkotsuCategoryCover? cover = toonkotsuCoverOf(
      toonkotsuMostRecentCoverPost([popular, recent, middle]),
    );
    expect(cover?.title, 'Recent One');
    expect(cover?.cover, contains('/wrecent01/recent.jpg'));
  });

  test('§717 a manga without cover cannot lend one; ties keep order', () {
    final Post noCover = manga(
      'xnocover1',
      'No Cover Newest',
      updatedAt: '2026-12-19T00:00:00Z',
      cover: null,
    );
    expect(noCover.preview, isNull);
    final Post first = manga(
      'wfirst001',
      'First Tied',
      updatedAt: '2026-12-18T00:00:00Z',
    );
    final Post second = manga(
      'wsecond01',
      'Second Tied',
      updatedAt: '2026-12-18T00:00:00Z',
    );
    expect(
      toonkotsuMostRecentCoverPost([noCover, first, second])?.id,
      first.id,
    );
    expect(toonkotsuMostRecentCoverPost([noCover]), isNull);
    expect(toonkotsuCoverOf(null), isNull);
  });

  test('§717 Latest seeds each category with its most recent manga', () {
    final List<ToonkotsuCategory> categories = parseToonkotsuCategories({
      'tags': [
        {'id': 'action', 'name': 'Action', 'group': 'genre'},
        {'id': 'academy', 'name': 'Academy', 'group': 'theme'},
        {'id': 'martial-arts', 'name': 'Martial Arts', 'group': 'genre'},
        {'id': 'webtoon', 'name': 'Webtoon', 'group': 'format'},
      ],
    });
    final List<Post> latest = [
      manga(
        'waction01',
        'Action Newest',
        updatedAt: '2026-12-18T12:40:44Z',
        tagNames: ['Action', 'Academy'],
        cover: 'action-new.jpg',
      ),
      manga(
        'waction02',
        'Action Older',
        updatedAt: '2026-12-17T12:40:44Z',
        tagNames: ['Action', 'Martial Arts'],
        cover: 'action-old.jpg',
      ),
      manga(
        'wromance1',
        'Romance Only',
        updatedAt: '2026-12-19T12:40:44Z',
        tagNames: ['Romance'],
        cover: 'romance.jpg',
      ),
    ];
    final Map<String, ToonkotsuCategoryCover> covers =
        toonkotsuCategoryCoversFromPosts(latest, categories);
    expect(covers['genre:Action']?.title, 'Action Newest');
    expect(covers['theme:Academy']?.title, 'Action Newest');
    expect(covers['genre:Martial_Arts']?.title, 'Action Older');
    // Absent from Latest: resolved per row, not faked.
    expect(covers.containsKey('format:Webtoon'), isFalse);
  });

  test('§717 browse answer cover is its most recent title', () {
    const String browse = r'''
3:["$","div",null,{"filters":{"tags":["Action"]},"result":{"items":[{"id":"wwzq61b2n","title":"Blue Lock","cover":"blue.jpg","updatedAt":"2026-12-01T15:21:03Z","tagNames":["Action"]},{"id":"wnewest01","title":"Newest Action","cover":"new.jpg","updatedAt":"2026-12-18T15:21:03Z","tagNames":["Action"]}],"total":2}}]
''';
    final ToonkotsuCategoryCover? cover = toonkotsuCoverOf(
      toonkotsuMostRecentCoverPost(toonkotsuBrowsePosts(browse)),
    );
    expect(cover?.title, 'Newest Action');
    expect(cover?.cover, contains('/wnewest01/new.jpg'));
  });
}
