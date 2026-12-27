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

  // §941 (Okami 2026-12-23): the advanced search options
  // as they stand are booru metatags (score/favcount/
  // inpool/ischild/isparent/date/status). They only show
  // on sources that really answer them; every other
  // Gallery source hides them or keeps only the options
  // its own search translator consumes (order:/rating:),
  // never a control that silently does nothing.
  static const _scoreFilter = NumberRangeFilterTag(
    tag: 'score',
    name: 'Score',
    min: 0,
    max: 100,
    division: 10,
    initial: NumberRange(20, comparison: NumberComparison.greaterThanOrEqual),
    icon: Icon(Icons.arrow_upward),
  );

  static const _favcountFilter = NumberRangeFilterTag(
    tag: 'favcount',
    name: 'Favorite count',
    min: 0,
    max: 100,
    division: 10,
    initial: NumberRange(20, comparison: NumberComparison.greaterThanOrEqual),
    icon: Icon(Icons.favorite),
  );

  static final _sortFilter = EnumFilterTag<PostOrder>(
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
  );

  /// Pawchive's own search (§873/§886): only the popular
  /// listing and the site random post exist; score/
  /// favcount orders map onto popular there, so they are
  /// not offered as separate choices.
  static const _pawchiveSortFilter = ChoiceFilterTag(
    tag: 'order',
    name: 'Sort by',
    options: [
      ChoiceFilterTagValue(value: null, name: 'Default'),
      ChoiceFilterTagValue(value: 'rank', name: 'Popular'),
      ChoiceFilterTagValue(value: 'random', name: 'Random'),
    ],
    icon: Icon(Icons.sort),
  );

  static final _ratingFilter = EnumFilterTag(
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
  );

  static const _poolFilter = BooleanFilterTag(
    tag: 'inpool',
    name: 'Pool',
    description: 'Has pool',
    tristate: true,
  );

  static const _childFilter = BooleanFilterTag(
    tag: 'ischild',
    name: 'Child',
    description: 'Is child post',
    tristate: true,
  );

  static const _parentFilter = BooleanFilterTag(
    tag: 'isparent',
    name: 'Parent',
    description: 'Is parent post',
    tristate: true,
  );

  static const _dateFilter = ChoiceFilterTag(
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
  );

  static const _statusFilter = ChoiceFilterTag(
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
  );

  static NestedFilterTag _nested(List<FilterTag> filters) => NestedFilterTag(
    tag: 'tags',
    decode: TagMap.new,
    encode: (value) => TagMap.from(value).toString(),
    filters: filters,
  );

  /// The full booru advanced options, unchanged, for the
  /// booru family (e621/Danbooru/Gelbooru/Kurosearch and
  /// unknown/custom hosts, which may be self-hosted
  /// boorus answering the same metatags).
  static final tagsFilter = _nested([
    _scoreFilter,
    _favcountFilter,
    _sortFilter,
    _ratingFilter,
    _poolFilter,
    _childFilter,
    _parentFilter,
    _dateFilter,
    _statusFilter,
  ]);

  /// §941: the advanced options [host] really supports,
  /// or null when the source has no verified advanced
  /// search of its own — the bubble then shows only the
  /// Tags field, never booru controls that do nothing.
  /// Sort/Rating survive only where the source translator
  /// consumes order:/rating: (Itaku, MangaDex, Komga,
  /// BOOTH, Yerf VCL); Pawchive keeps its own sort.
  /// §942 (Okami 2026-12-23): Derpibooru/Philomena has
  /// its own advanced search — score/faves ranges, rating
  /// tags, sf/sd sort fields and created_at ranges (search
  /// syntax page). Only the options the Philomena
  /// translator really sends: score:/favcount: ranges
  /// become score.*/faves.*, rating: becomes the rating
  /// tag, order: becomes sf/sd, date: becomes
  /// created_at.gt. Pool/Child/Parent/Status are booru
  /// metatags Philomena does not answer, so they stay out.
  static const _philomenaSortFilter = ChoiceFilterTag(
    tag: 'order',
    name: 'Sort by',
    options: [
      ChoiceFilterTagValue(value: null, name: 'Default'),
      ChoiceFilterTagValue(value: 'id_desc', name: 'New'),
      ChoiceFilterTagValue(value: 'score', name: 'Score'),
      ChoiceFilterTagValue(value: 'favcount', name: 'Favorites'),
      ChoiceFilterTagValue(value: 'rank', name: 'Rank'),
      ChoiceFilterTagValue(value: 'commentcount', name: 'Comments'),
    ],
    icon: Icon(Icons.sort),
  );

  /// §943 (Okami 2026-12-23): FurAffinity has its own
  /// advanced search — order-by relevancy/date/popularity
  /// with direction, rating-general/mature/adult
  /// checkboxes, type checkboxes (already the Gallery
  /// chips) and the range date select. Only what the
  /// translator really sends: order: relevancy/new/id/
  /// rank, rating:s/q/e as General/Mature/Adult, date:
  /// day/week/month/year as range 1day/7days/30days/
  /// 1year. Mode stays extended (required for the
  /// @keywords/@lower operators), so no match-mode
  /// control is offered. FA forces sign-in, no guest.
  static const _furAffinitySortFilter = ChoiceFilterTag(
    tag: 'order',
    name: 'Sort by',
    options: [
      ChoiceFilterTagValue(value: null, name: 'Default'),
      ChoiceFilterTagValue(value: 'relevancy', name: 'Relevancy'),
      ChoiceFilterTagValue(value: 'new', name: 'Newest'),
      ChoiceFilterTagValue(value: 'id', name: 'Oldest'),
      ChoiceFilterTagValue(value: 'rank', name: 'Popular'),
    ],
    icon: Icon(Icons.sort),
  );

  static const _furAffinityRatingFilter = ChoiceFilterTag(
    tag: 'rating',
    name: 'Rating',
    options: [
      ChoiceFilterTagValue(value: null, name: 'All'),
      ChoiceFilterTagValue(value: 's', name: 'General'),
      ChoiceFilterTagValue(value: 'q', name: 'Mature'),
      ChoiceFilterTagValue(value: 'e', name: 'Adult'),
    ],
    icon: Icon(Icons.question_mark),
  );

  /// §1013 (Okami 2026-12-25 14:11-14:12 CST): nhentai's
  /// own advanced search — the site functions tag:/
  /// artist:/parody:/character:/group:/language:/
  /// category:/pages:N/favorites:N/uploaded:Nd/
  /// title:"..."/jtitle:"...", applied in the search bar
  /// as e.g. `tag:"furry"`. Only controls the nhentai
  /// translator really sends; no booru score/rating/
  /// pool/status controls the site does not answer.
  static const _nhentaiSortFilter = ChoiceFilterTag(
    tag: 'order',
    name: 'Sort by',
    options: [
      ChoiceFilterTagValue(value: null, name: 'Default'),
      ChoiceFilterTagValue(value: 'score', name: 'Popular'),
      ChoiceFilterTagValue(value: 'popular-today', name: 'Popular today'),
      ChoiceFilterTagValue(value: 'popular-week', name: 'Popular week'),
    ],
    icon: Icon(Icons.sort),
  );

  static const _nhentaiLanguageFilter = ChoiceFilterTag(
    tag: 'language',
    name: 'Language',
    options: [
      ChoiceFilterTagValue(value: null, name: 'All'),
      ChoiceFilterTagValue(value: 'english', name: 'English'),
      ChoiceFilterTagValue(value: 'japanese', name: 'Japanese'),
      ChoiceFilterTagValue(value: 'chinese', name: 'Chinese'),
    ],
    icon: Icon(Icons.language),
  );

  static const _nhentaiCategoryFilter = ChoiceFilterTag(
    tag: 'category',
    name: 'Category',
    options: [
      ChoiceFilterTagValue(value: null, name: 'All'),
      ChoiceFilterTagValue(value: 'doujinshi', name: 'Doujinshi'),
      ChoiceFilterTagValue(value: 'manga', name: 'Manga'),
      ChoiceFilterTagValue(value: 'artist cg', name: 'Artist CG'),
      ChoiceFilterTagValue(value: 'game cg', name: 'Game CG'),
    ],
    icon: Icon(Icons.category),
  );

  static const _nhentaiPagesFilter = NumberRangeFilterTag(
    tag: 'pages',
    name: 'Pages',
    min: 0,
    max: 500,
    division: 50,
    initial: NumberRange(20, comparison: NumberComparison.greaterThanOrEqual),
    icon: Icon(Icons.menu_book),
  );

  static const _nhentaiFavoritesFilter = NumberRangeFilterTag(
    tag: 'favorites',
    name: 'Favorites',
    min: 0,
    max: 10000,
    division: 100,
    initial: NumberRange(100, comparison: NumberComparison.greaterThanOrEqual),
    icon: Icon(Icons.favorite),
  );

  static const _nhentaiUploadedFilter = ChoiceFilterTag(
    tag: 'uploaded',
    name: 'Uploaded',
    options: [
      ChoiceFilterTagValue(value: null, name: 'All'),
      ChoiceFilterTagValue(value: '<1d', name: 'Last day'),
      ChoiceFilterTagValue(value: '<7d', name: 'Last week'),
      ChoiceFilterTagValue(value: '<30d', name: 'Last Month'),
      ChoiceFilterTagValue(value: '<365d', name: 'Last Year'),
    ],
    icon: Icon(Icons.date_range),
  );

  static NestedFilterTag? tagsFilterFor(
    String host, {
    Map<String, String>? headers,
  }) {
    if (isNhentaiHost(host)) {
      return _nested([
        _nhentaiSortFilter,
        const TextFilterTag(tag: 'tag', name: 'Tag'),
        const TextFilterTag(tag: 'artist', name: 'Artist'),
        const TextFilterTag(tag: 'parody', name: 'Parody'),
        const TextFilterTag(tag: 'character', name: 'Character'),
        const TextFilterTag(tag: 'group', name: 'Group'),
        _nhentaiLanguageFilter,
        _nhentaiCategoryFilter,
        _nhentaiPagesFilter,
        _nhentaiFavoritesFilter,
        _nhentaiUploadedFilter,
        const TextFilterTag(tag: 'title', name: 'Title'),
        const TextFilterTag(tag: 'jtitle', name: 'Japanese title'),
      ]);
    }
    if (isHanimuHost(host)) {
      // §1097: only controls the Hanimu translator
      // really sends (sort new/popular, tag=, q=
      // artist text); no booru rating/pool controls.
      return _nested([
        const ChoiceFilterTag(
          tag: 'order',
          name: 'Sort by',
          options: [
            ChoiceFilterTagValue(value: null, name: 'New'),
            ChoiceFilterTagValue(value: 'score', name: 'Popular'),
          ],
          icon: Icon(Icons.sort),
        ),
        const TextFilterTag(tag: 'tag', name: 'Tag'),
        const TextFilterTag(tag: 'artist', name: 'Artist'),
      ]);
    }
    if (isPhilomenaHost(host)) {
      return _nested([
        _scoreFilter,
        _favcountFilter,
        _philomenaSortFilter,
        _ratingFilter,
        _dateFilter,
      ]);
    }
    if (isFurAffinityHost(host)) {
      return _nested([
        _furAffinitySortFilter,
        _furAffinityRatingFilter,
        _dateFilter,
      ]);
    }
    if (isPawchiveHost(host)) return _nested([_pawchiveSortFilter]);
    if (isKomgaIdentity(headers) ||
        _hostIs(host, 'itaku.ee') ||
        _hostIs(host, 'mangadex.org') ||
        _hostIs(host, 'booth.pm') ||
        isYerfVclHost(host)) {
      return _nested([_sortFilter, _ratingFilter]);
    }
    if (isKnownNonBooruHost(host)) {
      return null;
    }
    return tagsFilter;
  }

  static bool _hostIs(String host, String domain) {
    String name = host.trim().toLowerCase();
    final Uri? uri = Uri.tryParse(name);
    if (uri != null && uri.host.isNotEmpty) name = uri.host;
    if (name.startsWith('www.')) name = name.substring(4);
    return name == domain || name.endsWith('.$domain');
  }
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

/// §1066 (Okami, 2026-12-26 00:23 CST): Home stuck on
/// Image, chip taps did nothing, not only e621 — a
/// restored chip token in the tags outranked the
/// controller on every rebuild (§653 read-back), and
/// sources without a token-writing branch never
/// cleared it. Tapping a chip first strips every chip
/// token; server-side branches re-add their own.
String stripGalleryChipTokens(String? tags) => (tags ?? '')
    .split(RegExp(r'\s+'))
    .where((token) {
      final String lower = token.toLowerCase();
      return token.isNotEmpty &&
          !lower.startsWith('type:') &&
          lower != 'animated:true' &&
          lower != 'animated:false' &&
          !lower.startsWith('category:');
    })
    .join(' ');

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
