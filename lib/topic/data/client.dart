import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/topic/topic.dart';

class TopicClient {
  TopicClient({required this.dio, required this.identity});

  final Dio dio;
  final Identity identity;

  /// Query parameters authenticating a Philomena request, or empty
  /// when anonymous.
  Map<String, String> get _philomenaAuth =>
      philomenaAuthQuery(identity.headers);

  void _throwIfBluesky() {
    if (isItchHost(identity.host)) {
      throw UnsupportedError('itch.io forum is the Community page in Forum.');
    }
    if (isBlueskyHost(identity.host)) {
      throw UnsupportedError('Forums are not available on Bluesky.');
    }
    if (isPixivHost(identity.host)) {
      throw UnsupportedError('Forums are not available on Pixiv.');
    }
    if (isRedditHost(identity.host)) {
      throw UnsupportedError('Forums are not available on Reddit.');
    }
    if (isAnthroArtHost(identity.host)) {
      throw UnsupportedError('Forums are not available on anthro.art.');
    }
    if (isInkbunnyHost(identity.host)) {
      throw UnsupportedError('Forums are not available on Inkbunny.');
    }
    if (isRule34Host(identity.host)) {
      throw UnsupportedError('Forums are not available on Rule34 (Kurosearch).');
    }
    if (isReadOnlyCustomHostGalleryHost(identity.host)) {
      throw UnsupportedError(
        'Forums are not available on ${customHostDisplayName(identity.host)}.',
      );
    }
    if (isWildDreamHost(identity.host)) {
      throw UnsupportedError('Forums are not available on WildDream.');
    }
    if (isSoFurryHost(identity.host)) {
      throw UnsupportedError('Forums are not available on SoFurry.');
    }
    if (isFursuitDbHost(identity.host)) {
      throw UnsupportedError('Forums are not available on db.fursuit.me.');
    }
  }

  Future<Topic> get({required int id, CancelToken? cancelToken}) {
    _throwIfBluesky();
    return dio
        .get('/forum_topics/$id.json', cancelToken: cancelToken)
        .then((response) => E621Topic.fromJson(response.data));
  }

  Future<List<Topic>> page({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    _throwIfBluesky();
    return dio
        .get(
          '/forum_topics.json',
          queryParameters: {'page': page, 'limit': limit, ...?query}.toQuery(),
          cancelToken: cancelToken,
        )
        .then(unwrapRailsArray)
        .then(
          (response) => (response.data as List)
              .map<Topic>((e) => E621Topic.fromJson(e))
              .toList(),
        );
  }

  /// Philomena forums, from `GET /api/v1/json/forums`. There is no
  /// global topic list on Philomena: topics live under a forum, so
  /// the forums list is the entry point of the Topics page.
  Future<List<PhilomenaForum>> philomenaForums({
    CancelToken? cancelToken,
  }) async {
    _throwIfBluesky();
    final Response response = await dio.get(
      '/api/v1/json/forums',
      queryParameters: {..._philomenaAuth}.toQuery(),
      cancelToken: cancelToken,
    );
    final List<dynamic> forums =
        (response.data as Map<String, dynamic>)['forums'] as List? ?? [];
    return forums.map<PhilomenaForum>(PhilomenaForum.fromJson).toList();
  }

  /// Topics of one Philomena forum, oldest stickies first, then by
  /// last reply (the API's default order).
  Future<List<PhilomenaForumTopic>> philomenaTopics({
    required String forum,
    int? page,
    int? limit,
    CancelToken? cancelToken,
  }) async {
    _throwIfBluesky();
    final Response response = await dio.get(
      '/api/v1/json/forums/$forum/topics',
      queryParameters: {
        'page': page ?? 1,
        'per_page': limit ?? 75,
        ..._philomenaAuth,
      }.toQuery(),
      cancelToken: cancelToken,
    );
    final List<dynamic> topics =
        (response.data as Map<String, dynamic>)['topics'] as List? ?? [];
    return topics
        .map<PhilomenaForumTopic>((e) => PhilomenaForumTopic.fromJson(forum, e))
        .toList();
  }

  /// Posts of one Philomena forum topic, oldest first (the API's
  /// default order, which is the reading order).
  Future<List<PhilomenaForumPost>> philomenaTopicPosts({
    required String forum,
    required String topic,
    int? page,
    int? limit,
    CancelToken? cancelToken,
  }) async {
    _throwIfBluesky();
    final Response response = await dio.get(
      '/api/v1/json/forums/$forum/topics/$topic/posts',
      queryParameters: {
        'page': page ?? 1,
        'per_page': limit ?? 75,
        ..._philomenaAuth,
      }.toQuery(),
      cancelToken: cancelToken,
    );
    final List<dynamic> posts =
        (response.data as Map<String, dynamic>)['posts'] as List? ?? [];
    return posts.map<PhilomenaForumPost>(PhilomenaForumPost.fromJson).toList();
  }
}
