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
  /// Ponybooru, Tantabus) instead of an e621/Danbooru host.
  bool get _isPhilomena => isPhilomenaHost(identity.host);

  /// The stored Philomena API key for this identity, or `null` when
  /// browsing anonymously. Sent as the `key` query parameter Philomena
  /// reads — never as a header (see [philomenaApiKeyHeader]).
  String? get _philomenaKey => philomenaApiKey(identity.headers);

  /// Query parameters authenticating a Philomena request, or empty
  /// when anonymous.
  Map<String, String> get _philomenaAuth =>
      philomenaAuthQuery(identity.headers);

  /// This host's "Everything" filter id, or `null` when it has no
  /// verified one (searches then use the site default filter).
  int? get _philomenaFilterId => philomenaFilterIdForHost(identity.host);

  void _throwIfPhilomena(String action) {
    if (_isPhilomena) {
      throw UnsupportedError(
        '$action is not supported on Philomena hosts '
        '(Derpibooru, Furbooru, Ponybooru, Tantabus).',
      );
    }
  }

  /// Throws when a Philomena action needs a signed-in identity (an API
  /// key), because the server has no such thing for anonymous users.
  void _throwIfPhilomenaAnonymous(String action) {
    if (_isPhilomena && _philomenaKey == null) {
      throw UnsupportedError(
        '$action requires signing in with an API key. '
        'Add the account (username + API key) instead of browsing as Guest.',
      );
    }
  }

  static const String _philomenaWebSessionHelp =
      'Connect the website session: open this account, tap Edit, then '
      '"Website session", and sign in on the website (tick "Remember me").';

  /// Throws when a Philomena write needs a website session, because
  /// the JSON API has no fave/vote endpoints and the website's HTML
  /// endpoints only accept a signed-in session cookie. Every
  /// platform has a way to connect one now: the embedded WebView on
  /// mobile, a native browser window on desktop (see
  /// [philomenaDesktopWebView]).
  void _throwIfPhilomenaNoWebSession(String action) {
    if (_isPhilomena && !hasPhilomenaWebSession(identity.headers)) {
      throw UnsupportedError(
        '$action needs a website session, not just an API '
        'key. $_philomenaWebSessionHelp',
      );
    }
  }

  /// Performs one Philomena website write (`fave` or `vote` on the
  /// HTML endpoint) inside a real browser — the hidden embedded
  /// WebView on mobile ([PhilomenaWebExecutor]), the hidden native
  /// browser window on desktop ([PhilomenaDesktopWebExecutor]) —
  /// which passes Anubis, unlike Dio. The CSRF token is read fresh
  /// from the browser page's own meta tag on every write, so there
  /// is no cached token to go stale.
  Future<void> _philomenaWrite({
    required int id,
    required String action,
    required String method,
    Map<String, dynamic>? data,
  }) async {
    if (philomenaDesktopWebView) {
      await PhilomenaDesktopWebExecutor.write(
        host: identity.host,
        path: '/images/$id/$action',
        method: method,
        body: data,
      );
      return;
    }
    await PhilomenaWebExecutor.write(
      path: '/images/$id/$action',
      method: method,
      body: data,
    );
  }

  Future<Post> get({required int id, CancelToken? cancelToken}) {
    if (_isPhilomena) {
      return dio
          .get(
            '/api/v1/json/images/$id',
            queryParameters: {
              ..._philomenaAuth,
              if (_philomenaFilterId != null) 'filter_id': _philomenaFilterId,
            }.toQuery(),
            cancelToken: cancelToken,
          )
          .then((response) {
            final Map<String, dynamic> data =
                response.data as Map<String, dynamic>;
            final Post post = PhilomenaPost.fromJson(data['image']);
            return PhilomenaPost.applyInteractions([
              post,
            ], parsePhilomenaInteractions(data['interactions'])).first;
          });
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
  }) async {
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
    // A search is a single request, so on a mobile connection a
    // transient failure fails the whole page ("Failed to load
    // posts" on the first tap into a pool, fixed only by "Try
    // again"). Retry with a growing backoff instead of making the
    // user tap: the failure can outlast a short retry (a burst of
    // requests, or a bad stretch of connection, can fail requests
    // for half a minute — one pool tap needed six manual retries),
    // so the waits grow 1s, 2s, 4s, 8s and one tap rides it out.
    for (int attempt = 0; attempt < 5; attempt++) {
      try {
        final Response response = await dio.get(
          '/api/v1/json/search/images',
          queryParameters: {
            'page': page,
            // e621 defaults to 75 posts per page; Philomena's own default
            // is smaller, so pass the same default explicitly.
            'per_page': limit ?? 75,
            'q': q,
            // e621 `order:` metatags in the query become `sf`/`sd`
            // parameters (see [philomenaSortFromQuery]); the translator
            // already dropped them from `q`.
            ...philomenaSortFromQuery(tags),
            ..._philomenaAuth,
            if (_philomenaFilterId != null) 'filter_id': _philomenaFilterId,
          }.toQuery(),
          cancelToken: cancelToken,
        );
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;
        final List<Post> posts = (data['images'] as List)
            .map<Post>(PhilomenaPost.fromJson)
            .toList();
        return PhilomenaPost.applyInteractions(
          posts,
          parsePhilomenaInteractions(data['interactions']),
        );
      } on Object catch (error) {
        if (attempt == 4) rethrow;
        // A 501 is the site's anti-bot challenge: wait 10 seconds
        // instead of retrying immediately (see
        // [philomenaRetryDelay]).
        await Future<void>.delayed(philomenaRetryDelay(attempt, error));
      }
    }
    throw StateError('unreachable');
  }

  /// Philomena-only: the Pools section for a comic/series tag — the
  /// total image count and the first image in oldest-first (reading)
  /// order. The app's search never surfaces the `total`, so this reads
  /// it straight from the search response (`per_page: 1`, sorted by
  /// creation date ascending). The tag is sent with underscores:
  /// Philomena reads a space-separated `q` as one tag name, so the
  /// raw name (`comic:friendship is dragons`) would work here, but
  /// the search page that opens the pool goes through the translator,
  /// which splits on whitespace — underscores keep both paths equal.
  Future<({int total, Post? first})> philomenaPool({
    required String tag,
    CancelToken? cancelToken,
  }) async {
    if (!_isPhilomena) {
      throw UnsupportedError(
        'Pools for comics and series are only supported on Philomena '
        'hosts (Derpibooru, Furbooru, Ponybooru, Tantabus).',
      );
    }
    // A pool cover is one search per visible tile, so on a mobile
    // connection a transient failure leaves the tile black for good
    // (the query errors and nothing re-runs it). Retry with a
    // growing backoff instead: the failure can outlast a short
    // retry, so the waits grow 1s, 2s, 4s, 8s.
    for (int attempt = 0; attempt < 5; attempt++) {
      try {
        final Response response = await dio.get(
          '/api/v1/json/search/images',
          queryParameters: {
            'page': 1,
            'per_page': 1,
            'q': tag.replaceAll(' ', '_'),
            'sf': 'created_at',
            'sd': 'asc',
            ..._philomenaAuth,
            if (_philomenaFilterId != null) 'filter_id': _philomenaFilterId,
          }.toQuery(),
          cancelToken: cancelToken,
        );
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;
        final List<dynamic> images = data['images'] as List? ?? const [];
        final Post? first = images.isEmpty
            ? null
            : PhilomenaPost.applyInteractions([
                PhilomenaPost.fromJson(images.first),
              ], parsePhilomenaInteractions(data['interactions'])).first;
        return (total: data['total'] as int? ?? 0, first: first);
      } on Object catch (error) {
        if (attempt == 4) rethrow;
        // A 501 is the site's anti-bot challenge: wait 10 seconds
        // instead of retrying immediately (see
        // [philomenaRetryDelay]).
        await Future<void>.delayed(philomenaRetryDelay(attempt, error));
      }
    }
    throw StateError('unreachable');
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
    if (_isPhilomena) {
      // Philomena votes live on the website, not in the JSON API
      // (there is no vote route under /api/v1/json — verified live:
      // POST /api/v1/json/images/:id/vote is a 404). They are
      // idempotent server-side: POST (re)places the vote in either
      // direction, DELETE removes it
      // (`lib/philomena/image_votes.ex`: the existing direction is
      // removed before the requested one is inserted). e1547 calls
      // vote with `replace: false` to remove the current vote and
      // `replace: true` to set it, so those map to DELETE and POST.
      _throwIfPhilomenaAnonymous('Voting');
      _throwIfPhilomenaNoWebSession('Voting');
      if (!replace) {
        return _philomenaWrite(id: id, action: 'vote', method: 'DELETE');
      }
      return _philomenaWrite(
        id: id,
        action: 'vote',
        method: 'POST',
        data: {'up': upvote},
      );
    }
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
    if (_isPhilomena) {
      // Philomena's server-side favorites are the `my:faves` search,
      // which only works with an API key (anonymous it is a 400).
      _throwIfPhilomenaAnonymous('Server-side favorites');
      return _searchPhilomena(
        page: page,
        limit: limit,
        query: {'tags': 'my:faves'},
        cancelToken: cancelToken,
      ).then(_filter);
    }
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
    if (_isPhilomena) {
      // `POST /images/:id/fave` on the website — the JSON API has no
      // fave route (verified live: POST /api/v1/json/images/:id/fave
      // is a 404). Idempotent server-side (any existing fave is
      // removed before inserting).
      _throwIfPhilomenaAnonymous('Adding server-side favorites');
      _throwIfPhilomenaNoWebSession('Adding server-side favorites');
      return _philomenaWrite(id: postId, action: 'fave', method: 'POST');
    }
    return dio.post('/favorites.json', queryParameters: {'post_id': postId});
  }

  Future<void> removeFavorite(int postId) {
    if (_isPhilomena) {
      _throwIfPhilomenaAnonymous('Removing server-side favorites');
      _throwIfPhilomenaNoWebSession('Removing server-side favorites');
      return _philomenaWrite(id: postId, action: 'fave', method: 'DELETE');
    }
    return dio.delete('/favorites/$postId.json');
  }
}
