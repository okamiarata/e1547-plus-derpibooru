import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1192 (Okami 2026-12-30 11:55 CST, PC build
/// §1162–§1189): «la home de itaku realmente no esta
/// mostrando lo nuevo» — app grid vs site Images Newest.
void main() {
  test('home query is the site Newest shape', () {
    final Map<String, Object?> params = itakuImagesQueryParams(
      itakuSearchQuery(''),
      pageSize: 30,
    );
    expect(params['ordering'], '-date_added');
    // §1225: proven API shape — '' is all time; empty
    // filters omitted (the UI-label shape 400s signed-in).
    expect(params['date_range'], '');
    // §1276 HAR: site Home sends these verbatim.
    expect(params['by_following'], 'false');
    expect(params['text'], '');
    expect(params['liked_status'], '');
    expect(params['use_blacklist'], 'true');
    expect(params.containsKey('is_video'), isFalse);
    expect(params['visibility'], ['PUBLIC']);
    expect(params['maturity_rating'], ['SFW', 'Questionable', 'NSFW']);
  });

  test('video chip and NSFW-off maturity stay server-side', () {
    final ItakuSearchQuery query = itakuSearchQuery(
      'type:video',
    ).withMaturityRatings(const ['SFW', 'Questionable']);
    final Map<String, Object?> params = itakuImagesQueryParams(
      query,
      pageSize: 18,
      cursor: 'abc',
    );
    expect(params['is_video'], 'true');
    expect(params['ordering'], '-date_added');
    expect(params['maturity_rating'], ['SFW', 'Questionable']);
    expect(params['cursor'], 'abc');
  });

  test('hot and favorites keep their own ordering', () {
    expect(
      itakuImagesQueryParams(
        itakuSearchQuery('order:score'),
        pageSize: 30,
      )['ordering'],
      '-num_likes',
    );
    expect(
      itakuImagesQueryParams(
        itakuSearchQuery('fav:someone'),
        pageSize: 30,
        starsOf: 7,
      )['ordering'],
      '-like_date',
    );
  });
  amendmentTests();
}

/// §1192 enmienda (Okami 2026-12-30 11:57 CST): «estaba
/// seleccionado video, pero aun asi puedes ver que no se
/// estan trayendo todso los posts» — All grid incomplete.
void amendmentTests() {
  test('all merges images and text, chips stay single-leg', () {
    // §1255 supersedes: Home/All is Images feed only.
    expect(itakuSearchQuery('').allTypes, isFalse);
    expect(itakuSearchQuery('type:all').allTypes, isFalse);
    expect(itakuSearchQuery('type:image').allTypes, isFalse);
    expect(itakuSearchQuery('type:video').allTypes, isFalse);
    expect(itakuSearchQuery('type:reading').allTypes, isFalse);
    expect(itakuSearchQuery('fav:someone').allTypes, isFalse);
    expect(itakuSearchQuery('').asTextPosts().textPosts, isTrue);
  });

  test('composite cursor round-trips and exhausts', () {
    final String? cursor = itakuAllCursor('img-cursor', null);
    final legs = itakuDecodeAllCursor(cursor);
    expect(legs.composite, isTrue);
    expect(legs.images, 'img-cursor');
    expect(legs.text, isNull);
    expect(itakuAllCursor(null, null), isNull);
    expect(itakuDecodeAllCursor(null).composite, isFalse);
  });

  test('merge is newest-first without cover duplicates', () {
    Post row(int id, int day, {List<int> children = const []}) => Post(
      id: id,
      file: null,
      sample: null,
      preview: null,
      width: 400,
      height: 400,
      ext: 'jpg',
      size: 0,
      variants: null,
      tags: const {'general': []},
      uploaderId: 1,
      uploaderName: 'someone',
      createdAt: DateTime.utc(2026, 12, day),
      updatedAt: DateTime.utc(2026, 12, day),
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.s,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: '',
      sources: const [],
      pools: const [],
      relationships: Relationships(
        parentId: null,
        hasChildren: children.isNotEmpty,
        hasActiveChildren: children.isNotEmpty,
        children: children,
      ),
    );
    final List<Post> merged = itakuMergeAllPosts(
      [row(1, 28), row(2, 30)],
      [
        row(-9, 29, children: [2]),
        row(-10, 31),
      ],
    );
    expect(merged.map((post) => post.id), [-10, 2, 1]);
  });

  test('pending overflow rides the composite cursor', () {
    Post row(int id, int day) => Post(
      id: id,
      file: null,
      sample: null,
      preview: null,
      width: 400,
      height: 400,
      ext: 'jpg',
      size: 0,
      variants: null,
      tags: const {
        'general': ['wolf'],
      },
      uploaderId: 1,
      uploaderName: 'someone',
      createdAt: DateTime.utc(2026, 12, day),
      updatedAt: DateTime.utc(2026, 12, day),
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.s,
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
    // §1192 orden: first row must be the newest overall,
    // not merely present in Newest further down.
    final List<Post> merged = itakuMergeAllPosts(
      [row(1, 28), row(2, 30)],
      [row(-3, 29)],
    );
    expect(merged.first.id, 2);
    final String? cursor = itakuAllCursor(
      'img',
      'txt',
      pending: merged.skip(1).toList(),
    );
    final legs = itakuDecodeAllCursor(cursor);
    expect(legs.pending.map((post) => post.id), [-3, 1]);
    expect(legs.pending.first.createdAt, DateTime.utc(2026, 12, 29));
  });
}
