import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/data/rule34_wiki.dart';
import 'package:e1547/wiki/wiki.dart';

class WikiClient {
  WikiClient({required this.dio});

  final Dio dio;

  Future<Wiki> get({required int id, CancelToken? cancelToken}) =>
      _get(id.toString(), cancelToken: cancelToken);

  Future<Wiki> getByTitle({required String title, CancelToken? cancelToken}) =>
      _get(title, cancelToken: cancelToken);

  void _throwIfBluesky() {
    if (isBlueskyHost(dio.options.baseUrl)) {
      throw UnsupportedError('Bluesky has no wiki.');
    }
    if (isPixivHost(dio.options.baseUrl)) {
      throw UnsupportedError('Pixiv has no wiki.');
    }
    if (isRedditHost(dio.options.baseUrl)) {
      throw UnsupportedError('Reddit has no wiki in the app.');
    }
    if (isAnthroArtHost(dio.options.baseUrl)) {
      throw UnsupportedError('anthro.art has no wiki in the app.');
    }
    if (isInkbunnyHost(dio.options.baseUrl)) {
      throw UnsupportedError('Inkbunny has no wiki in the app.');
    }
    if (isReadOnlyCustomHostGalleryHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        '${customHostDisplayName(dio.options.baseUrl)} has no '
        'wiki in the app.',
      );
    }
    if (isWildDreamHost(dio.options.baseUrl)) {
      throw UnsupportedError('WildDream has no wiki in the app.');
    }
    if (isSoFurryHost(dio.options.baseUrl)) {
      throw UnsupportedError('SoFurry has no wiki in the app.');
    }
    if (isFursuitDbHost(dio.options.baseUrl)) {
      throw UnsupportedError('db.fursuit.me has no wiki in the app.');
    }
  }

  Future<Wiki> _get(String lookup, {CancelToken? cancelToken}) async {
    // §960 Rule34 does have a wiki: read its entry in-app
    // (Kurosearch stays the only frontend, no split).
    if (isRule34Host(dio.options.baseUrl)) {
      final String tag = lookup.trim().toLowerCase().replaceAll(' ', '_');
      final Rule34TagWiki? cached = await Rule34TagWikiCache.instance.get(tag);
      try {
        final Response<String> page = await dio.get<String>(
          rule34WikiUrl(tag),
          options: Options(responseType: ResponseType.plain),
          cancelToken: cancelToken,
        );
        final String body = parseRule34WikiBody(page.data ?? '', tag: tag);
        if (body.isEmpty && cached != null && cached.hasEntry) {
          return _rule34Wiki(cached);
        }
        final Rule34TagWiki info = Rule34TagWiki(
          name: tag,
          body: body,
          count: cached?.count ?? 0,
          category: cached?.category ?? 0,
          relatedTags: rule34WikiRelatedTags(page.data ?? '', tag: tag),
        );
        if (info.hasEntry) await Rule34TagWikiCache.instance.save(info);
        return _rule34Wiki(info);
      } on Object {
        if (cached != null) return _rule34Wiki(cached);
        rethrow;
      }
    }
    _throwIfBluesky();
    return dio
        .get('/wiki_pages/$lookup.json', cancelToken: cancelToken)
        .then((response) => E621Wiki.fromJson(response.data));
  }

  Wiki _rule34Wiki(Rule34TagWiki info) => Wiki(
    id: 0,
    title: info.name,
    body: info.body,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    otherNames: info.relatedTags,
  );

  Future<List<Wiki>> page({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    if (isRule34Host(dio.options.baseUrl)) {
      final String title = (query?['search[title]'] ?? '').trim();
      if (title.isEmpty) return const [];
      final Wiki wiki = await _get(title, cancelToken: cancelToken);
      return wiki.body.trim().isEmpty ? const [] : [wiki];
    }
    _throwIfBluesky();
    return dio
        .get(
          '/wiki_pages.json',
          queryParameters: {'page': page, 'limit': limit, ...?query},
          cancelToken: cancelToken,
        )
        .then(unwrapRailsArray)
        .then(
          (response) =>
              (response.data as List).map<Wiki>(E621Wiki.fromJson).toList(),
        );
  }
}
