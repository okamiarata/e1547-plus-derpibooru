import 'dart:math';

import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';

class PostClient {
  PostClient({
    required this.dio,
    required this.pools,
    required this.traits,
    required this.identity,
  });

  final Dio dio;
  final PoolClient pools;
  final ValueNotifier<Traits> traits;
  final Identity identity;

  /// Whether this client talks to a Philomena host (Derpibooru, Furbooru,
  /// Ponybooru) instead of an e621/Danbooru host.
  bool get _isPhilomena => isPhilomenaHost(identity.host);

  void _throwIfPhilomena(String action) {
    if (_isPhilomena) {
      throw UnsupportedError(
        '$action is not supported on Philomena hosts '
        '(Derpibooru, Furbooru, Ponybooru).',
      );
    }
  }

  Future<Post> get({required int id, CancelToken? cancelToken}) {
    if (_isPhilomena) {
      return dio
          .get(
            '/api/v1/json/images/$id',
            queryParameters: {
              if (philomenaFilterId != null) 'filter_id': philomenaFilterId,
            }.toQuery(),
            cancelToken: cancelToken,
          )
          .then(
            (response) => PhilomenaPost.fromJson(
              (response.data as Map<String, dynamic>)['image'],
            ),
          );
    }
    return dio
        .get(
          '/posts/$id.json',
          queryParameters: {'v2': true, 'mode': 'extended'},
          cancelToken: cancelToken,
        )
        .then((response) => E621Post.fromJson(response.data));
  }

  Future<List<Post>> page({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) => _search(
    page: page,
    limit: limit,
    query: query,
    cancelToken: cancelToken,
  ).then(_filter);

  Future<List<Post>> _search({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    if (_isPhilomena) {
      return _searchPhilomena(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    return dio
        .get(
          '/posts.json',
          queryParameters: {
            'page': page,
            'limit': limit,
            'v2': true,
            'mode': 'extended',
            ...?query,
          }.toQuery(),
          cancelToken: cancelToken,
        )
        .then(
          (response) =>
              (response.data as List).map<Post>(E621Post.fromJson).toList(),
        );
  }

  /// Philomena search: `GET /api/v1/json/search/images`.
  ///
  /// The response is an object (`{"total": ..., "images": [...]}`), not a
  /// bare list like e621's. The e621 tag query is translated to a Philomena
  /// `q` value; when [rawQuery] is true the tags are sent as-is instead
  /// (used by [byIds], which builds a Philomena-native `id:a || id:b`
  /// query — the e621 `id:a,b` form matches nothing on Philomena).
  Future<List<Post>> _searchPhilomena({
    int? page,
    int? limit,
    QueryMap? query,
    bool rawQuery = false,
    CancelToken? cancelToken,
  }) {
    final String tags = query?['tags'] ?? '';
    // Philomena returns 0 results for an empty `q` (verified live:
    // `q=` -> total 0), while e621 returns everything. The home page
    // uses an empty query for Philomena identities (no default
    // homeTags), so an empty query must become `*` ("everything",
    // total 3,514,659) or the home screen stays blank.
    final String translated = rawQuery
        ? tags
        : translateE621QueryToPhilomena(tags);
    final String q = translated.trim().isEmpty ? '*' : translated;
    return dio
        .get(
          '/api/v1/json/search/images',
          queryParameters: {
            'page': page,
            // e621 defaults to 75 posts per page; Philomena's own default
            // is smaller, so pass the same default explicitly.
            'per_page': limit ?? 75,
            'q': q,
            if (philomenaFilterId != null) 'filter_id': philomenaFilterId,
          }.toQuery(),
          cancelToken: cancelToken,
        )
        .then(
          (response) =>
              ((response.data as Map<String, dynamic>)['images'] as List)
                  .map<Post>(PhilomenaPost.fromJson)
                  .toList(),
        );
  }

  /// Filters out "broken" posts.
  /// Flash posts are considered to be broken by default, since we will not be able to display them.
  /// Censored posts, which have contentious tags and are unavailable to anonymous users, are also considered broken.
  /// Posts which are not deleted but have no file are censored.
  List<Post> _filter(List<Post> posts) => posts
      .whereNot((post) => !post.isDeleted && post.file == null)
      .whereNot((post) => post.ext == 'swf')
      .toList();

  Future<List<Post>> byIds({
    required List<int> ids,
    bool hidden = false,
    CancelToken? cancelToken,
  }) async {
    if (ids.isEmpty) return [];
    if (_isPhilomena) {
      // Philomena has no `id:a,b` list syntax (it matches nothing); ids
      // are combined with `||` instead. Verified against the live API.
      // `hidden` has no Philomena equivalent and is ignored.
      List<Post> found = await _searchPhilomena(
        query: {'tags': ids.map((id) => 'id:$id').join(' || ')},
        limit: min(ids.length, maxPageLimit),
        rawQuery: true,
        cancelToken: cancelToken,
      );
      Map<int, Post> table = {for (Post e in found) e.id: e};
      return ids.map((e) => table[e]).nonNulls.toList();
    }
    String filter = 'id:${ids.join(',')}';
    if (hidden) filter = '$filter status:any';
    List<Post> found = await _search(
      query: {'tags': filter},
      limit: min(ids.length, maxPageLimit),
      cancelToken: cancelToken,
    );
    if (!hidden) found = _filter(found);
    Map<int, Post> table = {for (Post e in found) e.id: e};
    return ids.map((e) => table[e]).nonNulls.toList();
  }

  Future<List<PartialPost>> artistRecommendations({
    required int id,
    int? limit,
    CancelToken? cancelToken,
  }) {
    _throwIfPhilomena('Artist recommendations');
    return dio
        .get(
          '/posts/$id/similar/artist.json',
          queryParameters: {'limit': limit}.toQuery(),
          cancelToken: cancelToken,
        )
        .then((response) {
          final Map<int, PartialPost> posts = {
            for (final PartialPost post
                in (response.data['post_data'] as List).map(
                  E621Post.partialFromJson,
                ))
              post.id: post,
          };
          return [
            for (final Map<String, dynamic> result
                in (response.data['results'] as List)
                    .cast<Map<String, dynamic>>())
              if (posts[result['post_id']] case final PartialPost post) post,
          ];
        });
  }

  Future<List<Post>> byTags({
    required List<String> tags,
    int? page,
    int? limit,
    CancelToken? cancelToken,
  }) async {
    page ??= 1;
    tags = tags.where((e) => !e.contains(' ') && !e.contains(':')).toList();
    if (tags.isEmpty) return [];
    int max = 40;
    int pages = (tags.length / max).ceil();
    int chunkSize = (tags.length / pages).ceil();

    int tagPage = page % pages != 0 ? page % pages : pages;
    int sitePage = (page / pages).ceil();

    List<String> chunk = tags
        .sublist((tagPage - 1) * chunkSize)
        .take(chunkSize)
        .toList();
    String filter = chunk.map((e) => '~$e').join(' ');
    return this.page(
      page: sitePage,
      query: {'tags': filter},
      limit: limit,
      cancelToken: cancelToken,
    );
  }

  Future<void> update({required int id, required Map<String, String?> data}) {
    _throwIfPhilomena('Editing posts');
    return dio.put('/posts/$id.json', data: FormData.fromMap(data));
  }

  Future<void> vote({
    required int id,
    required bool upvote,
    required bool replace,
  }) {
    _throwIfPhilomena('Voting');
    return dio.post(
      '/posts/$id/votes.json',
      queryParameters: {'score': upvote ? 1 : -1, 'no_unvote': replace},
    );
  }

  Future<List<Post>> favorites({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    _throwIfPhilomena('Server-side favorites');
    return dio
        .get(
          '/favorites.json',
          queryParameters: {
            'page': page,
            'limit': limit,
            'v2': true,
            'mode': 'extended',
            // may not contain tags, or we get redirected to a html page
            ...?(query?..remove('tags')),
          },
          cancelToken: cancelToken,
        )
        .then(
          (response) => (response.data as List<dynamic>)
              .map<Post>(E621Post.fromJson)
              .where((post) => !post.isDeleted && post.file != null)
              .toList(),
        );
  }

  Future<void> addFavorite(int postId) {
    _throwIfPhilomena('Adding server-side favorites');
    return dio.post('/favorites.json', queryParameters: {'post_id': postId});
  }

  Future<void> removeFavorite(int postId) {
    _throwIfPhilomena('Removing server-side favorites');
    return dio.delete('/favorites/$postId.json');
  }
}
