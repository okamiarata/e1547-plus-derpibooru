import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/data/furaffinity.dart';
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

  // Technically missing users()
  Future<User> get({required int id, CancelToken? cancelToken}) {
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
