import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/data/pawchive.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';

class TagClient {
  TagClient({required this.dio, this.rule34UserId, this.rule34ApiKey});

  static final Logger _suggestLogger = Logger('TagSuggest');

  final Dio dio;

  /// §688 Rule34 (Kurosearch) own credentials, only set
  /// for a Rule34 identity: tag suggestions read the
  /// official dapi tag index with them (help: a tag has
  /// name, type and count). Never sent anywhere else.
  final String? rule34UserId;
  final String? rule34ApiKey;

  // Technically missing get()
  Future<List<Tag>> page({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    if (isFurAffinityHost(dio.options.baseUrl)) {
      // FurAffinity has no tag list endpoint (tags only exist on
      // submission pages), so tag lists cannot be loaded.
      throw UnsupportedError(
        'Tag lists are not available on FurAffinity: tags only '
        'exist on submission pages.',
      );
    }
    if (isTwitterHost(dio.options.baseUrl)) {
      // Twitter has no tag system at all (only `#hashtags` in
      // tweet text), so tag lists cannot be loaded.
      throw UnsupportedError(
        'Tag lists are not available on Twitter / X: Twitter has '
        'no tag system.',
      );
    }
    if (isDeviantArtHost(dio.options.baseUrl)) {
      // DeviantArt tags only exist per deviation (via oEmbed), so
      // tag lists cannot be loaded.
      throw UnsupportedError(
        'Tag lists are not available on DeviantArt in the app: tags '
        'only exist on deviations.',
      );
    }
    if (isYerfHost(dio.options.baseUrl)) {
      // Yerf has no tag system at all, so tag lists cannot be
      // loaded.
      throw UnsupportedError(
        'Tag lists are not available on Yerf: the archive has no '
        'tag system.',
      );
    }
    if (isIwiftpHost(dio.options.baseUrl)) {
      // §679: file archive, no tag system; folder paths
      // ride as tags on posts only.
      throw UnsupportedError(
        'Tag lists are not available on IWIFTP: search by '
        'file name words or folder:<path> instead.',
      );
    }
    if (isPawchiveHost(dio.options.baseUrl)) {
      // §872 popular tags page (HAR tags), cached.
      final String prefix = (query?['search[name_matches]'] ?? '')
          .replaceAll('*', '')
          .trim();
      return _pawchiveTags(
        prefix: prefix,
        page: page ?? 1,
        limit: limit ?? 50,
        cancelToken: cancelToken,
      );
    }
    if (isYerfVclHost(dio.options.baseUrl)) {
      // §678: /api/v1/tags?q=<prefix> (guest, verified live).
      final String prefix = (query?['search[name_matches]'] ?? '')
          .replaceAll('*', '')
          .trim();
      return _yerfVclTags(
        prefix: prefix,
        limit: limit ?? 50,
        cancelToken: cancelToken,
      );
    }
    if (isBlueskyHost(dio.options.baseUrl)) {
      // Bluesky has hashtags, not a tag system: no tag list.
      throw UnsupportedError(
        'Tag lists are not available on Bluesky: Bluesky has '
        'hashtags, not tags.',
      );
    }
    if (isPixivHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Tag lists are not available on Pixiv: search by tag '
        'word instead.',
      );
    }
    if (isRedditHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Tag lists are not available on Reddit: search '
        'r/<subreddit> or by words instead.',
      );
    }
    if (isAnthroArtHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Tag lists are not available on anthro.art: search by '
        'tag word instead.',
      );
    }
    if (isInkbunnyHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Tag lists are not available on Inkbunny: search by '
        'keyword instead.',
      );
    }
    if (isRule34Host(dio.options.baseUrl)) {
      // §688: tag list from the official dapi tag index,
      // ordered by count, prefix from the name query.
      final String prefix = (query?['search[name_matches]'] ?? '')
          .replaceAll('*', '')
          .trim();
      return _rule34Tags(
        prefix: prefix,
        limit: limit ?? 50,
        cancelToken: cancelToken,
      );
    }
    if (isWildDreamHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Tag lists are not available on WildDream: search by '
        'keyword/tag word instead.',
      );
    }
    if (isSoFurryHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Tag lists are not available on SoFurry: open an '
        'author with user:<handle> instead.',
      );
    }
    if (isTailspaceHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Tag lists are not available on Tailspace: search by '
        'words or artist instead.',
      );
    }
    if (isFurPicHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Tag lists are not available on FurPic: search by '
        'user:, character: or fursuit: instead.',
      );
    }
    if (isCustomHostGalleryHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Tag lists are not available on '
        '${customHostDisplayName(dio.options.baseUrl)}: search '
        'by user: or words instead.',
      );
    }
    if (isFursuitDbHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Tag lists are not available on db.fursuit.me: search '
        'by species:, maker: or owner: instead.',
      );
    }
    return dio
        .get(
          '/tags.json',
          // §1366: null page/limit travelled as empty
          // `page=&limit=`; omit them instead.
          queryParameters: {
            if (page != null) 'page': page,
            if (limit != null) 'limit': limit,
            ...?query,
          },
          cancelToken: cancelToken,
        )
        .then(unwrapRailsArray)
        .then((response) => response.data.map<Tag>(E621Tag.fromJson).toList());
  }

  Future<List<TagPreview>> preview({
    required String tags,
    CancelToken? cancelToken,
  }) {
    if (isFurAffinityHost(dio.options.baseUrl)) {
      throw UnsupportedError('Tag previews are not available on FurAffinity.');
    }
    if (isTwitterHost(dio.options.baseUrl)) {
      throw UnsupportedError('Tag previews are not available on Twitter / X.');
    }
    if (isDeviantArtHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Tag previews are not available on DeviantArt in the app.',
      );
    }
    if (isYerfHost(dio.options.baseUrl)) {
      throw UnsupportedError('Tag previews are not available on Yerf.');
    }
    if (isBlueskyHost(dio.options.baseUrl)) {
      throw UnsupportedError('Tag previews are not available on Bluesky.');
    }
    if (isPixivHost(dio.options.baseUrl)) {
      throw UnsupportedError('Tag previews are not available on Pixiv.');
    }
    if (isRedditHost(dio.options.baseUrl)) {
      throw UnsupportedError('Tag previews are not available on Reddit.');
    }
    if (isAnthroArtHost(dio.options.baseUrl)) {
      throw UnsupportedError('Tag previews are not available on anthro.art.');
    }
    if (isInkbunnyHost(dio.options.baseUrl)) {
      throw UnsupportedError('Tag previews are not available on Inkbunny.');
    }
    if (isRule34Host(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Tag previews are not available on Rule34 (Kurosearch).',
      );
    }
    if (isWildDreamHost(dio.options.baseUrl)) {
      throw UnsupportedError('Tag previews are not available on WildDream.');
    }
    if (isSoFurryHost(dio.options.baseUrl)) {
      throw UnsupportedError('Tag previews are not available on SoFurry.');
    }
    if (isFursuitDbHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Tag previews are not available on db.fursuit.me.',
      );
    }
    if (isTailspaceHost(dio.options.baseUrl)) {
      throw UnsupportedError('Tag previews are not available on Tailspace.');
    }
    if (isFurPicHost(dio.options.baseUrl)) {
      throw UnsupportedError('Tag previews are not available on FurPic.');
    }
    if (isCustomHostGalleryHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Tag previews are not available on '
        '${customHostDisplayName(dio.options.baseUrl)}.',
      );
    }
    return dio
        .post(
          '/tags/preview.json',
          data: {'tags': tags},
          cancelToken: cancelToken,
        )
        .then(unwrapRailsArray)
        .then(
          (response) => response.data
              .map<TagPreview>(
                (json) => TagPreview.fromJson(json as Map<String, dynamic>),
              )
              .toList(),
        );
  }

  Future<List<Tag>> autocomplete({
    String? search,
    int? limit,
    int? category,
    CancelToken? cancelToken,
  }) async {
    search ??= '';
    if (isPhilomenaHost(dio.options.baseUrl)) {
      return _autocompletePhilomena(search: search, cancelToken: cancelToken);
    }
    if (isFurAffinityHost(dio.options.baseUrl)) {
      // FurAffinity has no tag autocomplete endpoint: the search
      // form suggests nothing, so neither does the app.
      return [];
    }
    if (isTwitterHost(dio.options.baseUrl)) {
      // Twitter has no tag autocomplete either: search is free
      // text (`/2/typeahead` is out of v1).
      return [];
    }
    if (isBlueskyHost(dio.options.baseUrl)) {
      // No hashtag autocomplete endpoint: search is free text.
      return [];
    }
    if (isInkbunnyHost(dio.options.baseUrl)) {
      return _autocompleteInkbunny(search: search, cancelToken: cancelToken);
    }
    if (isIwiftpHost(dio.options.baseUrl)) {
      return [];
    }
    if (isPawchiveHost(dio.options.baseUrl)) {
      // §872 autocomplete from the same popular-tags
      // index; `tag:<name>` opens the site tag page.
      if (search.length < 2 || search.contains(':')) return [];
      return _pawchiveTags(
        prefix: search,
        page: 1,
        limit: 3,
      ).catchError((Object _) => <Tag>[]);
    }
    if (isYerfVclHost(dio.options.baseUrl)) {
      if (search.length < 3 || search.contains(':')) return [];
      return _yerfVclTags(
        prefix: search,
        limit: 3,
        cancelToken: cancelToken,
      ).catchError((Object _) => <Tag>[]);
    }
    if (isRule34Host(dio.options.baseUrl)) {
      // §688 Kurosearch suggestions: name + type + count
      // from the official dapi tag index with the user's
      // own credentials; modifier prefix (+/-/~/super:)
      // is handled by the suggestion layer.
      final String value = search.replaceFirst(RegExp(r'^[+\-~]'), '');
      if (value.length < 2 || value.contains(':')) return [];
      return _rule34Tags(prefix: value, limit: 30, cancelToken: cancelToken)
          .then((tags) {
            _suggestLogger.info('TagSuggest leg', {
              'host': 'kurosearch.com',
              'outcome': tags.isEmpty ? 'empty' : 'ok',
              'count': tags.length,
            });
            return tags.take(8).toList();
          })
          .catchError((Object _) {
            _suggestLogger.info('TagSuggest leg', {
              'host': 'kurosearch.com',
              'outcome': 'error',
            });
            return <Tag>[];
          });
    }
    if (isPixivHost(dio.options.baseUrl) ||
        isRedditHost(dio.options.baseUrl) ||
        isAnthroArtHost(dio.options.baseUrl) ||
        isFursuitDbHost(dio.options.baseUrl) ||
        isReadOnlyCustomHostGalleryHost(dio.options.baseUrl) ||
        isWildDreamHost(dio.options.baseUrl) ||
        isSoFurryHost(dio.options.baseUrl)) {
      return [];
    }
    if (isDeviantArtHost(dio.options.baseUrl) ||
        isYerfHost(dio.options.baseUrl)) {
      // DeviantArt tags only exist per deviation (via oEmbed) and
      // yerf has no tags at all: there is nothing to complete.
      return [];
    }
    if (isMangaDexHost(dio.options.baseUrl)) {
      return _autocompleteMangaDex(search: search, cancelToken: cancelToken);
    }
    // §962: known non-booru sources without a real tag
    // suggestion route suggest nothing honestly; falling
    // through to the e621 route only 404s and shows the
    // error box while typing. Unknown/custom hosts keep
    // it (a self-hosted Danbooru answers it).
    if (isKnownNonBooruHost(dio.options.baseUrl) ||
        isCustomHostGalleryHost(dio.options.baseUrl)) {
      return [];
    }
    if (search.contains(':')) return [];
    if (category == null) {
      if (search.length < 3) return [];
      return dio
          .get(
            '/tags/autocomplete.json',
            queryParameters: {'search[name_matches]': search},
            cancelToken: cancelToken,
          )
          .then(unwrapRailsArray)
          .then(
            (response) =>
                response.data.map<Tag>(E621Tag.fromJson).take(8).toList(),
          );
    } else {
      return page(
        limit: limit,
        query: {
          'search[name_matches]': '$search*',
          'search[category]': category,
          'search[order]': 'count',
        }.toQuery(),
      );
    }
  }

  /// §872 Pawchive popular tags (`/posts/tags`, HAR
  /// tags: 2000 name+count rows), cached for the run.
  /// Tag names keep the site spelling (spaces); the
  /// search token is `tag:<name_with_underscores>`.
  static List<PawchiveTag>? _pawchiveTagsCache;

  Future<List<Tag>> _pawchiveTags({
    required String prefix,
    required int page,
    required int limit,
    CancelToken? cancelToken,
  }) async {
    List<PawchiveTag>? tags = _pawchiveTagsCache;
    if (tags == null) {
      final Response response = await dio.get(
        '$pawchiveBaseUrl/posts/tags',
        options: Options(
          headers: const {
            'User-Agent': pawchiveUserAgent,
            'Accept': 'text/html',
          },
          responseType: ResponseType.plain,
        ),
        cancelToken: cancelToken,
      );
      tags = pawchiveTagsFromHtml(response.data as String? ?? '');
      if (tags.isEmpty) {
        throw UnsupportedError(
          'Pawchive answered the tags page without tags. '
          'Try again in a moment.',
        );
      }
      _pawchiveTagsCache = tags;
    }
    final String needle = prefix.trim().toLowerCase().replaceAll('_', ' ');
    final List<PawchiveTag> matched = [
      for (final PawchiveTag tag in tags)
        if (needle.isEmpty || tag.name.toLowerCase().contains(needle)) tag,
    ];
    final int perPage = limit.clamp(1, 200);
    return [
      for (final PawchiveTag tag
          in matched.skip((page - 1) * perPage).take(perPage))
        Tag(
          id: 0,
          name: 'tag:${tag.name.replaceAll(' ', '_')}',
          count: tag.count,
          category: TagCategory.general.id,
        ),
    ];
  }

  /// §688 Rule34 tags by name prefix from the official
  /// dapi (`s=tag&q=index&name_pattern=<prefix>%&
  /// orderby=count`) with the user's own credentials.
  /// Type mapping (help types): 0 general, 1 artist,
  /// 3 copyright, 4 character, 5 metadata.
  Future<List<Tag>> _rule34Tags({
    required String prefix,
    required int limit,
    CancelToken? cancelToken,
  }) async {
    final String? userId = rule34UserId?.trim();
    final String? apiKey = rule34ApiKey?.trim();
    if (userId == null || userId.isEmpty || apiKey == null || apiKey.isEmpty) {
      return [];
    }
    final Response response = await dio.get(
      '$rule34ApiBaseUrl/index.php',
      queryParameters: {
        'page': 'dapi',
        's': 'tag',
        'q': 'index',
        'json': 1,
        'limit': limit.clamp(1, 1000),
        'orderby': 'count',
        if (prefix.isNotEmpty) 'name_pattern': '$prefix%',
        'api_key': apiKey,
        'user_id': userId,
      },
      cancelToken: cancelToken,
    );
    final Object? data = response.data;
    final List<dynamic> rows = data is List
        ? data
        : data is Map && data['tag'] is List
        ? data['tag'] as List
        : const [];
    int categoryOf(Object? type) => switch (int.tryParse('$type') ?? 0) {
      1 => TagCategory.artist.id,
      3 => TagCategory.copyright.id,
      4 => TagCategory.character.id,
      5 => TagCategory.meta.id,
      _ => TagCategory.general.id,
    };
    return [
      for (final Object? row in rows)
        if (row is Map && '${row['name'] ?? ''}'.isNotEmpty)
          Tag(
            id: int.tryParse('${row['id'] ?? 0}') ?? 0,
            name: '${row['name']}',
            count: int.tryParse('${row['count'] ?? 0}') ?? 0,
            category: categoryOf(row['type']),
          ),
    ];
  }

  /// §678 Yerf VCL tags by name prefix, with the site's
  /// category names mapped to the app's tag categories.
  Future<List<Tag>> _yerfVclTags({
    required String prefix,
    required int limit,
    CancelToken? cancelToken,
  }) async {
    if (prefix.isEmpty) return [];
    final Response response = await dio.get(
      'https://vcl.yerf.org/api/v1/tags',
      queryParameters: {'q': prefix, 'limit': limit.clamp(1, 200)},
      options: Options(
        headers: const {'User-Agent': 'FluffyHoofs/1.0 (by okamiarata)'},
      ),
      cancelToken: cancelToken,
    );
    final Object? items = response.data is Map
        ? (response.data as Map)['items']
        : null;
    if (items is! List) return [];
    return [
      for (final Object? row in items)
        if (row is Map && '${row['name'] ?? ''}'.isNotEmpty)
          Tag(
            id: 0,
            name: '${row['name']}',
            count: (row['post_count'] as num?)?.toInt() ?? 0,
            category:
                TagCategory.byName('${row['category'] ?? 'general'}')?.id ?? 0,
          ),
    ];
  }

  Future<List<Tag>> _autocompleteInkbunny({
    required String search,
    CancelToken? cancelToken,
  }) async {
    if (search.length < 3 || search.contains(':')) return [];
    try {
      final Response response = await dio.get(
        '$inkbunnyBaseUrl/api_search_autosuggest.php',
        queryParameters: {
          'keyword': search.replaceAll('_', ' '),
          // General + Nudity + Mild Violence only: suggestions
          // never need the Sexual/Strong Violence mask, and
          // search itself filters locally by NSFW setting.
          'ratingsmask': '11100',
        },
        cancelToken: cancelToken,
      );
      final Object? data = response.data;
      final List<dynamic> rows = data is List
          ? data
          : data is Map && data['keywords'] is List
          ? data['keywords'] as List
          : const [];
      return [
        for (final Object? row in rows)
          if (row is Map)
            Tag(
              id: int.tryParse('${row['id'] ?? row['keyword_id'] ?? 0}') ?? 0,
              name:
                  '${row['singleword'] ?? row['value'] ?? row['keyword_name'] ?? ''}'
                      .trim()
                      .toLowerCase()
                      .replaceAll(RegExp(r'\s+'), '_'),
              count: int.tryParse('${row['submissions_count'] ?? 0}') ?? 0,
              category: 0,
            ),
      ].where((tag) => tag.name.isNotEmpty).take(3).toList();
    } on Object {
      return [];
    }
  }

  /// §962 MangaDex suggestions from its real public
  /// taxonomy (`GET api.mangadex.org/manga/tag`, the
  /// same list Categories uses §718), cached per run.
  /// Names insert with underscores, as search reads them.
  static List<Tag>? _mangaDexTagsCache;

  Future<List<Tag>> _autocompleteMangaDex({
    required String search,
    CancelToken? cancelToken,
  }) async {
    final String value = search.replaceFirst(RegExp(r'^[+\-~]'), '').trim();
    if (value.length < 2 || value.contains(':')) return [];
    try {
      List<Tag>? tags = _mangaDexTagsCache;
      if (tags == null) {
        final Response response = await dio.get(
          'https://api.mangadex.org/manga/tag',
          cancelToken: cancelToken,
        );
        final Object? data = response.data is Map
            ? (response.data as Map)['data']
            : null;
        tags = [
          for (final Object? row in data is List ? data : const [])
            if (row is Map &&
                row['attributes'] is Map &&
                (row['attributes'] as Map)['name'] is Map &&
                '${((row['attributes'] as Map)['name'] as Map)['en'] ?? ''}'
                    .isNotEmpty)
              Tag(
                id: 0,
                name: '${((row['attributes'] as Map)['name'] as Map)['en']}'
                    .toLowerCase()
                    .replaceAll(' ', '_'),
                count: 0,
                category: TagCategory.general.id,
              ),
        ];
        if (tags.isNotEmpty) _mangaDexTagsCache = tags;
      }
      final String needle = value.toLowerCase().replaceAll(' ', '_');
      final List<Tag> matched =
          [
            for (final Tag tag in tags)
              if (tag.name.contains(needle)) tag,
          ]..sort((a, b) {
            final int byPrefix =
                (b.name.startsWith(needle) ? 1 : 0) -
                (a.name.startsWith(needle) ? 1 : 0);
            return byPrefix != 0 ? byPrefix : a.name.compareTo(b.name);
          });
      return matched.take(8).toList();
    } on Object {
      return [];
    }
  }

  /// Philomena tag search: `GET /api/v1/json/search/tags?q=...`.
  ///
  /// Unlike the e621 path, a `:` in the search text is allowed (Philomena
  /// tag searches accept it). If the endpoint fails or the response has an
  /// unexpected shape, an empty list is returned instead of breaking the
  /// post search that triggered the autocomplete.
  Future<List<Tag>> _autocompletePhilomena({
    required String search,
    CancelToken? cancelToken,
  }) async {
    if (search.length < 3) return [];
    try {
      final Response response = await dio.get(
        '/api/v1/json/search/tags',
        queryParameters: {'q': search, 'page': 1}.toQuery(),
        cancelToken: cancelToken,
      );
      final List<dynamic> tags =
          (response.data as Map<String, dynamic>)['tags'] as List? ?? [];
      return tags.map<Tag>(PhilomenaTag.fromJson).take(8).toList();
    } on Object catch (_) {
      return [];
    }
  }

  Future<String?> aliases({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    // §1367: hosts without a tag-alias endpoint answer
    // null honestly (class §1366 Philomena/§939 MangaDex);
    // throwing UnsupportedError made FollowSync log a
    // skipped alias lookup for every empty follow, every
    // sync (FurAffinity Android log 2027-01-01 10:22 CST).
    if (isFurAffinityHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isTwitterHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isDeviantArtHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isYerfHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isBlueskyHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isPixivHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isPhilomenaHost(dio.options.baseUrl)) {
      // §1366 (Okami, 2027-01-01 10:11 CST): Philomena
      // has no e621 /tag_aliases.json; asking answered
      // 400 page=&limit= once per empty follow, every
      // sync. Tag aliases there resolve inside search
      // itself, so no alias is the honest answer.
      return Future<String?>.value();
    }
    if (isMangaDexHost(dio.options.baseUrl)) {
      // §939: MangaDex has no tag-alias endpoint; asking
      // /tag_aliases.json there returns the HTML app shell,
      // which crashed FollowSync on the List cast. No alias
      // is the honest answer, not an exception the sync
      // cannot survive.
      return Future<String?>.value();
    }
    if (isRedditHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isAnthroArtHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isInkbunnyHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isRule34Host(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isFursuitDbHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isWildDreamHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isSoFurryHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isTailspaceHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isFurPicHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    if (isCustomHostGalleryHost(dio.options.baseUrl)) {
      return Future<String?>.value(); // §1367 no alias endpoint: honest null
    }
    return dio
        .get(
          '/tag_aliases.json',
          queryParameters: {
            if (page != null) 'page': page,
            if (limit != null) 'limit': limit,
            ...?query,
          },
          cancelToken: cancelToken,
        )
        .then(unwrapRailsArray)
        .then((response) {
          // §939 defensive: a host without this endpoint can
          // answer an HTML shell (String) or another shape;
          // that means no alias, never a cast crash in
          // FollowSync.
          final Object? data = response.data;
          if (data is! List) return null;
          return data
              .whereType<Map<String, dynamic>>()
              .where((e) => e['status'] != 'deleted')
              .map((e) => e['consequent_name'])
              .whereType<String>()
              .firstOrNull;
        });
  }

  /// §960 Rule34 tag wiki for the tag sheet: entry body
  /// from the wiki view page, type/count from the official
  /// tag index (§688). Kurosearch stays the only frontend —
  /// no rule34.xxx preset or split, the entry renders in
  /// the app. Entries already read are cached on device;
  /// offline, or when the wiki page fails, the cached copy
  /// is served instead of "No wiki entry".
  Future<Rule34TagWiki> rule34TagWiki({
    required String name,
    CancelToken? cancelToken,
  }) async {
    if (!isRule34Host(dio.options.baseUrl)) {
      throw UnsupportedError('Tag wiki is only supported on Rule34 hosts.');
    }
    final String tag = name.trim().toLowerCase().replaceAll(' ', '_');
    final Rule34TagWiki? cached = await Rule34TagWikiCache.instance.get(tag);
    try {
      final List<Tag> matches = await _rule34Tags(
        prefix: tag,
        limit: 20,
        cancelToken: cancelToken,
      );
      final Tag? exact = matches.firstWhereOrNull(
        (e) => e.name.toLowerCase() == tag,
      );
      String body = '';
      List<String> related = const [];
      try {
        final Response<String> page = await dio.get<String>(
          rule34WikiUrl(tag),
          options: Options(responseType: ResponseType.plain),
          cancelToken: cancelToken,
        );
        final String html = page.data ?? '';
        body = parseRule34WikiBody(html, tag: tag);
        related = rule34WikiRelatedTags(html, tag: tag);
      } on Object {
        // Wiki page unreachable: keep type/count, and the
        // cached body below when there is one.
      }
      if (body.isEmpty && cached != null && cached.hasEntry) {
        return cached;
      }
      final Rule34TagWiki info = Rule34TagWiki(
        name: tag,
        body: body,
        count: exact?.count ?? cached?.count ?? 0,
        category: exact?.category ?? cached?.category ?? 0,
        relatedTags: related.isNotEmpty
            ? related
            : cached?.relatedTags ?? const [],
      );
      if (info.hasEntry) await Rule34TagWikiCache.instance.save(info);
      return info;
    } on Object {
      if (cached != null) return cached;
      rethrow;
    }
  }

  /// Philomena tag info: the tag's description, aliases and
  /// implications, and — for creator tags — the linked Derpibooru
  /// user. Returns null when no tag matches [name] exactly.
  ///
  /// Aliases and implied tags arrive as slugs and are resolved to
  /// names through the tag show endpoint (which looks a tag up by
  /// its slug); a slug that no longer resolves is skipped. The
  /// associated user is resolved by name through their uploads, so
  /// a user with no uploads cannot be linked.
  Future<PhilomenaTagInfo?> philomenaTagInfo({
    required String name,
    CancelToken? cancelToken,
  }) async {
    if (!isPhilomenaHost(dio.options.baseUrl)) {
      throw UnsupportedError('Tag info is only supported on Philomena hosts.');
    }
    final Response response = await dio.get(
      '/api/v1/json/search/tags',
      queryParameters: {'q': name, 'per_page': 5}.toQuery(),
      cancelToken: cancelToken,
    );
    final Object? rawTags = (response.data as Map<String, dynamic>)['tags'];
    final List<dynamic> tags = rawTags is List ? rawTags : [];
    final dynamic match = tags.firstWhereOrNull(
      (e) =>
          (e as Map<String, dynamic>)['name']?.toString().toLowerCase() ==
          name.toLowerCase(),
    );
    if (match == null) return null;
    final Map<String, dynamic> tag = match as Map<String, dynamic>;

    Future<String?> resolveSlug(String slug) async {
      try {
        final Response res = await dio.get(
          '/api/v1/json/tags/$slug',
          cancelToken: cancelToken,
        );
        final Object? raw = (res.data as Map<String, dynamic>)['tag'];
        if (raw is Map<String, dynamic>) return raw['name'] as String?;
        return null;
      } on Object catch (_) {
        return null;
      }
    }

    List<String> slugs(dynamic value) =>
        (value as List? ?? []).whereType<String>().toList();

    final String? aliasedSlug = tag['aliased_tag'] as String?;
    final List<String> aliasSlugs = slugs(tag['aliases']);
    final List<String> impliedSlugs = slugs(tag['implied_tags']);
    final List<String> impliedBySlugs = slugs(tag['implied_by_tags']);
    final List<String?> resolved = await Future.wait([
      if (aliasedSlug != null) resolveSlug(aliasedSlug),
      ...aliasSlugs.map(resolveSlug),
      ...impliedSlugs.map(resolveSlug),
      ...impliedBySlugs.map(resolveSlug),
    ]);
    int cursor = 0;
    final String? aliasedTag = aliasedSlug == null ? null : resolved[cursor++];
    List<String> take(int count) {
      final List<String> names = resolved
          .sublist(cursor, cursor + count)
          .whereType<String>()
          .toList();
      cursor += count;
      return names;
    }

    int? associatedUserId;
    String? associatedUserName;
    const Set<String> creatorNamespaces = {
      'artist',
      // Tantabus names its artists `creator:` (Derpibooru uses `artist:`).
      'creator',
      'colorist',
      'editor',
      'photographer',
      'commissioner',
    };
    final String? namespace = tag['namespace'] as String?;
    final String? nameInNamespace = tag['name_in_namespace'] as String?;
    if (namespace != null &&
        creatorNamespaces.contains(namespace) &&
        nameInNamespace != null &&
        nameInNamespace.isNotEmpty) {
      associatedUserId = await philomenaUserIdByName(
        dio,
        null,
        nameInNamespace,
      );
      if (associatedUserId != null) {
        associatedUserName = nameInNamespace;
      }
    }

    return PhilomenaTagInfo.fromJson(
      tag,
      aliasedTag: aliasedTag,
      aliases: take(aliasSlugs.length),
      impliedTags: take(impliedSlugs.length),
      impliedByTags: take(impliedBySlugs.length),
      associatedUserId: associatedUserId,
      associatedUserName: associatedUserName,
    );
  }
}
