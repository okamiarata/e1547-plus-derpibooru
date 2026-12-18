import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'params.freezed.dart';

enum PostOrder {
  newest('new'),
  score('score'),
  updated('updated'),
  favcount('favcount'),
  rank('rank'),
  random('random');

  const PostOrder(this.value);

  final String value;
}

@freezed
abstract class PostParams with _$PostParams {
  const factory PostParams({String? tags}) = _PostParams;

  const PostParams._();

  QueryMap toQuery() => <String, Object?>{'tags': tags}.toQuery();

  /// The id of the pool this search lists, when its tags are a pool tag with
  /// at most an order.
  int? get poolId {
    final map = TagMap(tags);
    final id = int.tryParse(map['pool'] ?? '');
    if (id == null) return null;
    if (map.length == 1) return id;
    if (map.length == 2 && map['order'] != null) return id;
    return null;
  }

  /// Whether this search lists one pool/folder/collection
  /// (§102): a real `pool:<id>`, or a synthetic folder pool
  /// opened as a search (WildDream comic folder, DeviantArt
  /// collection/gallery folder, Tailspace collection/folder).
  /// Those pages get the book-button reading-mode menu like
  /// every other pool — never grid-only.
  bool get isPoolReaderSearch {
    if (poolId != null) return true;
    final TagMap map = TagMap(tags);
    return map['folder'] != null ||
        map['collection'] != null ||
        map['galleryfolder'] != null;
  }

  /// Whether this search gets the book-button
  /// reading-mode menu on [host] (§105): pool/folder
  /// searches everywhere, plus WildDream artist uploads
  /// and comic-type searches — Okami reads a WildDream
  /// artist's uploads as a sequence (sticker sheets
  /// #2…#5b in the capture) and asked for the same
  /// Grid/Read down/Sideways menu there. Loose uploads
  /// on other sources keep no reader menu, and the
  /// WildDream uploads page still opens in grid: the
  /// menu is offered, never forced.
  bool hasReaderMenu(String host) {
    if (isPoolReaderSearch) return true;
    if (!isWildDreamHost(host)) return false;
    final TagMap map = TagMap(tags);
    return map['user'] != null || map['type'] == 'comic';
  }

  bool get poolOldestFirst {
    final order = TagMap(tags)['order'];
    return order == null || order == 'pool';
  }

  static final tagsFilter = NestedFilterTag(
    tag: 'tags',
    decode: TagMap.new,
    encode: (value) => TagMap.from(value).toString(),
    filters: [
      const NumberRangeFilterTag(
        tag: 'score',
        name: 'Score',
        min: 0,
        max: 100,
        division: 10,
        initial: NumberRange(
          20,
          comparison: NumberComparison.greaterThanOrEqual,
        ),
        icon: Icon(Icons.arrow_upward),
      ),
      const NumberRangeFilterTag(
        tag: 'favcount',
        name: 'Favorite count',
        min: 0,
        max: 100,
        division: 10,
        initial: NumberRange(
          20,
          comparison: NumberComparison.greaterThanOrEqual,
        ),
        icon: Icon(Icons.favorite),
      ),
      EnumFilterTag<PostOrder>(
        tag: 'order',
        name: 'Sort by',
        values: PostOrder.values,
        valueMapper: (value) => value.value,
        nameMapper: (value) => switch (value) {
          PostOrder.newest => 'New',
          PostOrder.score => 'Score',
          PostOrder.updated => 'Updated',
          PostOrder.favcount => 'Favorites',
          PostOrder.rank => 'Rank',
          PostOrder.random => 'Random',
        },
        undefinedOption: const EnumFilterNullTagValue(name: 'Default'),
        icon: const Icon(Icons.sort),
      ),
      EnumFilterTag(
        tag: 'rating',
        name: 'Rating',
        values: Rating.values,
        valueMapper: (value) => value.name,
        nameMapper: (value) => switch (value) {
          Rating.s => 'Safe',
          Rating.q => 'Questionable',
          Rating.e => 'Explicit',
        },
        undefinedOption: const EnumFilterNullTagValue(name: 'All'),
        icon: const Icon(Icons.question_mark),
      ),
      const BooleanFilterTag(
        tag: 'inpool',
        name: 'Pool',
        description: 'Has pool',
        tristate: true,
      ),
      const BooleanFilterTag(
        tag: 'ischild',
        name: 'Child',
        description: 'Is child post',
        tristate: true,
      ),
      const BooleanFilterTag(
        tag: 'isparent',
        name: 'Parent',
        description: 'Is parent post',
        tristate: true,
      ),
      const ChoiceFilterTag(
        tag: 'date',
        name: 'Upload date',
        options: [
          ChoiceFilterTagValue(value: null, name: 'All'),
          ChoiceFilterTagValue(value: 'day', name: 'Last day'),
          ChoiceFilterTagValue(value: 'week', name: 'Last week'),
          ChoiceFilterTagValue(value: 'month', name: 'Last Month'),
          ChoiceFilterTagValue(value: 'year', name: 'Last Year'),
        ],
        icon: Icon(Icons.date_range),
      ),
      const ChoiceFilterTag(
        tag: 'status',
        name: 'Status',
        options: [
          ChoiceFilterTagValue(value: null, name: 'Default'),
          ChoiceFilterTagValue(value: 'active', name: 'Active'),
          ChoiceFilterTagValue(value: 'pending', name: 'Pending'),
          ChoiceFilterTagValue(value: 'deleted', name: 'Deleted'),
          ChoiceFilterTagValue(value: 'flagged', name: 'Flagged'),
          ChoiceFilterTagValue(value: 'any', name: 'Any'),
        ],
        icon: Icon(Icons.help),
      ),
    ],
  );
}

enum PostDisplayType { grid, comic, timeline, lateral }

/// Gallery pool display for a [ComicViewMode]: downward
/// reading is the comic list, sideways is page-by-page.
extension ComicViewModeDisplay on ComicViewMode {
  PostDisplayType get postDisplayType => switch (this) {
    ComicViewMode.grid => PostDisplayType.grid,
    ComicViewMode.vertical => PostDisplayType.comic,
    ComicViewMode.lateral => PostDisplayType.lateral,
  };
}

extension PostDisplayTypeMode on PostDisplayType {
  ComicViewMode get comicViewMode => switch (this) {
    PostDisplayType.grid => ComicViewMode.grid,
    PostDisplayType.comic => ComicViewMode.vertical,
    PostDisplayType.lateral => ComicViewMode.lateral,
    PostDisplayType.timeline => ComicViewMode.vertical,
  };
}

/// The content-type chip a persisted search already asks for.
///
/// Home tags survive restarts, so a stored `type:video` search
/// must reopen with Video selected — not All over video-only
/// results (phone evidence 2026-12-10).
GalleryContentType galleryContentTypeFromTags(String? tags) {
  final Set<GalleryContentType> types = galleryContentTypesFromTags(tags);
  return types.isEmpty ? GalleryContentType.all : types.first;
}

/// Every content type a search explicitly asks for (the
/// Gallery chip sends one; a typed query may union several).
Set<GalleryContentType> galleryContentTypesFromTags(String? tags) {
  final Set<String> tokens = (tags ?? '')
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toSet();
  return {
    // §653: every server-side token a chip writes must
    // read back as that chip on restore/source switch —
    // Philomena animated:true/false, Pixiv manga/ugoira
    // included. A stored Video query reopening with All
    // selected over video-only results was the bug.
    if (tokens.contains('type:image') ||
        tokens.contains('type:manga') ||
        tokens.contains('animated:false') ||
        tokens.contains('category:artwork,photography'))
      GalleryContentType.image,
    if (tokens.contains('type:video') ||
        tokens.contains('type:ugoira') ||
        tokens.contains('animated:true') ||
        tokens.contains('category:video'))
      GalleryContentType.video,
    if (tokens.contains('type:music') || tokens.contains('category:music'))
      GalleryContentType.music,
    if (tokens.contains('type:reading') || tokens.contains('category:writing'))
      GalleryContentType.reading,
    if (tokens.contains('type:web') ||
        tokens.contains('category:threedee,games') ||
        tokens.contains('category:threedee') ||
        tokens.contains('category:games'))
      GalleryContentType.web,
  };
}

/// Whether [post] belongs to any of [types]. A GIF is an
/// image submission as well as a Video-chip animation, so
/// Image accepts it; every other type is exact. Used to
/// drop mismatched figures a source search returned anyway
/// instead of reclassifying them to the selected chip.
bool postMatchesGalleryContentTypes(
  PostSummary post,
  Set<GalleryContentType> types, {
  bool furAffinityFlashSearch = false,
}) {
  if (types.isEmpty) return true;
  if (types.contains(GalleryContentType.image) && post.ext == 'gif') {
    return true;
  }
  // FurAffinity's flash-only search legitimately returns some
  // `t-image` figures (HAR 2026-12-10: 6 of 72 on page 2).
  // Keep them in Web without relabelling their image ext; the
  // submission detail resolves the real Flash file.
  if (furAffinityFlashSearch &&
      types.contains(GalleryContentType.web) &&
      post.contentType == GalleryContentType.image) {
    return true;
  }
  return types.contains(post.contentType);
}

class GalleryContentTypeController extends ValueNotifier<GalleryContentType> {
  GalleryContentTypeController([GalleryContentType? initial])
    : super(initial ?? GalleryContentType.all);
}

class PostDisplayController extends ValueNotifier<PostDisplayType> {
  PostDisplayController([PostDisplayType? initial, bool poolPreference = false])
    : super(initial ?? PostDisplayType.grid) {
    if (poolPreference) {
      loadComicViewMode().then((mode) => value = mode.postDisplayType);
    }
  }
}

class PostParamsController extends ValueNotifier<PostParams> {
  PostParamsController({PostParams? initial, this.canSearch = true})
    : super(initial ?? const PostParams());

  /// Whether the owning page offers search affordances, meaning the tag
  /// actions and the search button. The mutating methods below are not gated.
  final bool canSearch;

  void update(PostParams Function(PostParams) updater) =>
      value = updater(value);

  TagMap get _tagMap => TagMap(value.tags);

  void _writeTags(TagMap map) =>
      update((p) => p.copyWith(tags: map.toString()));

  void addTag(String tag) => _writeTags(_tagMap..add(tag));

  void removeTag(String tag) => _writeTags(_tagMap..remove(tag));

  void subtractTag(String tag) => addTag('-$tag');

  bool hasTag(String tag) => _tagMap.containsKey(tag);
}
