import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/data/furaffinity.dart';
import 'package:e1547/post/data/twitter.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';

class UserClient {
  UserClient({required this.dio, required this.identity});

  final Dio dio;
  final Identity identity;

  /// Whether this client talks to a Philomena host (Derpibooru,
  /// Furbooru, Ponybooru, Tantabus) instead of an e621/Danbooru host.
  bool get _isPhilomena => isPhilomenaHost(identity.host);

  /// Whether this client talks to FurAffinity instead of an
  /// e621/Danbooru host. FurAffinity user ids are UUIDs, not
  /// integers, so users are only ever looked up by name.
  bool get _isFurAffinity => isFurAffinityHost(identity.host);

  /// Whether this client talks to Twitter / X instead of an
  /// e621/Danbooru host. Profiles come from FxTwitter v2
  /// (`/2/profile/{handle}`); there is no `/2/user/{id}` endpoint,
  /// so users are only ever looked up by handle.
  bool get _isTwitter => isTwitterHost(identity.host);

  // Technically missing users()
  Future<User> get({required int id, CancelToken? cancelToken}) {
    if (_isTwitter) {
      // FxTwitter has no user-by-id endpoint: there is no integer
      // id to look up. Use [getByName] instead.
      throw UnsupportedError(
        'Twitter users cannot be looked up by numeric id. '
        'Use the username instead.',
      );
    }
    if (_isFurAffinity) {
      // FurAffinity user ids are UUIDs, not integers: there is no
      // integer id to look up. Use [getByName] instead.
      throw UnsupportedError(
        'FurAffinity users cannot be looked up by numeric id. '
        'Use the username instead.',
      );
    }
    if (_isPhilomena) {
      return dio
          .get(
            '/api/v1/json/profiles/$id',
            queryParameters: philomenaAuthQuery(identity.headers),
            cancelToken: cancelToken,
          )
          .then(
            (response) => PhilomenaUser.fromJson(
              (response.data as Map<String, dynamic>)['user'],
            ),
          );
    }
    return _get(id.toString(), cancelToken: cancelToken);
  }

  Future<User> getByName({
    required String name,
    CancelToken? cancelToken,
  }) async {
    if (_isTwitter) {
      // The profile endpoint carries the avatar, bio, follower
      // count and join date. It is flaky (verified live: the same
      // request 404s, then 200s), so a 404 — or a response without
      // a user — falls back to the timeline endpoint: every status
      // carries the author's full profile, so the newest status is
      // the profile.
      try {
        final Response response = await dio.get(
          '$fxTwitterApiBase/2/profile/$name',
          cancelToken: cancelToken,
        );
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;
        final Map<String, dynamic>? user =
            data['user'] as Map<String, dynamic>?;
        if (user != null) return twitterUserFromProfile(data);
      } on DioException catch (e) {
        if (e.response?.statusCode != 404) rethrow;
      }
      try {
        final Response response = await dio.get(
          '$fxTwitterApiBase/2/profile/$name/statuses',
          queryParameters: {'count': 1},
          cancelToken: cancelToken,
        );
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;
        final List<dynamic> results = data['results'] as List? ?? [];
        final Object? first = results.isNotEmpty ? results.first : null;
        final Map<String, dynamic>? author = first is Map<String, dynamic>
            ? first['author'] as Map<String, dynamic>?
            : null;
        if (author != null) return twitterUserFromProfile(author);
      } on DioException catch (_) {
        // The fallback failed too: the account really does not
        // exist, or the proxy is down — report the profile error.
      }
      throw UnsupportedError(
        'Could not load user $name on Twitter: the account does '
        'not exist or is protected.',
      );
    }
    if (_isFurAffinity) {
      // The user's own page carries the avatar, description, stats
      // and watch state. The page is the login form without a
      // session, so a missing username header means "not signed in".
      final Response response = await dio.get(
        '/user/$name/',
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
      final String html = response.data as String? ?? '';
      if (isCloudflareChallenge(response) || isFurAffinityChallengeHtml(html)) {
        throw UnsupportedError(furAffinityChallengeHelp);
      }
      return furAffinityUserPage(furAffinityParseHtml(html), name: name);
    }
    if (_isPhilomena) {
      // Philomena profiles are looked up by numeric id, and the JSON
      // API has no user search, so the name is resolved through the
      // image search (first upload by that user carries its id).
      final int? id = await philomenaUserIdByName(dio, identity.headers, name);
      if (id == null) {
        throw UnsupportedError(
          'Could not load user $name on this host: the profile can '
          'only be found through an upload, and this user has none.',
        );
      }
      return get(id: id, cancelToken: cancelToken);
    }
    return _get(name, cancelToken: cancelToken);
  }

  Future<List<PartialUser>> page({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    if (_isPhilomena) {
      // The JSON API has no user list or user search endpoint
      // (only `GET /profiles/:id`), so user lists cannot be loaded.
      throw UnsupportedError(
        'User lists are not available on Philomena hosts: the API has '
        'no user search endpoint.',
      );
    }
    if (_isFurAffinity) {
      // FurAffinity has no user list or user search endpoint either
      // (only `GET /user/:name/`), so user lists cannot be loaded.
      throw UnsupportedError(
        'User lists are not available on FurAffinity: the site has '
        'no user search endpoint.',
      );
    }
    if (_isTwitter) {
      // FxTwitter has no user list or user search endpoint
      // (`/2/search/users` exists in the spec but is not wired in
      // v1), so user lists cannot be loaded.
      throw UnsupportedError(
        'User lists are not available on Twitter / X: there is no '
        'user search endpoint in v1.',
      );
    }
    return dio
        .get(
          '/users.json',
          queryParameters: {'page': page, 'limit': limit, ...?query},
          cancelToken: cancelToken,
        )
        .then(unwrapRailsArray)
        .then(
          (response) => (response.data as List)
              .map<PartialUser>(E621User.partialFromJson)
              .toList(),
        );
  }

  Future<List<PartialUser>> byIds({
    required List<int> ids,
    CancelToken? cancelToken,
  }) => page(
    limit: ids.length,
    query: {'search[id]': ids.join(',')},
    cancelToken: cancelToken,
  );

  Future<List<PartialUser>> search({
    required String name,
    int? limit,
    CancelToken? cancelToken,
  }) => page(
    limit: limit,
    query: {
      'search[name_matches]': '$name*',
      'search[order]': 'post_upload_count',
    },
    cancelToken: cancelToken,
  );

  Future<User> _get(String lookup, {CancelToken? cancelToken}) => dio
      .get('/users/$lookup.json', cancelToken: cancelToken)
      .then((response) => E621User.fromJson(response.data));
}
