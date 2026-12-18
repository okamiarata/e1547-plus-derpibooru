import 'package:dio/dio.dart';
import 'package:e1547/reply/reply.dart';
import 'package:e1547/shared/shared.dart';

class ReplyClient {
  ReplyClient({required this.dio});

  final Dio dio;

  void _throwIfBluesky() {
    if (isItchHost(dio.options.baseUrl)) {
      throw UnsupportedError('itch.io forum is the Community page in Forum.');
    }
    if (isBlueskyHost(dio.options.baseUrl)) {
      throw UnsupportedError('Forums are not available on Bluesky.');
    }
    if (isPixivHost(dio.options.baseUrl)) {
      throw UnsupportedError('Forums are not available on Pixiv.');
    }
    if (isRedditHost(dio.options.baseUrl)) {
      throw UnsupportedError('Forums are not available on Reddit.');
    }
    if (isAnthroArtHost(dio.options.baseUrl)) {
      throw UnsupportedError('Forums are not available on anthro.art.');
    }
    if (isInkbunnyHost(dio.options.baseUrl)) {
      throw UnsupportedError('Forums are not available on Inkbunny.');
    }
    if (isRule34Host(dio.options.baseUrl)) {
      throw UnsupportedError('Forums are not available on Rule34 (Kurosearch).');
    }
    if (isReadOnlyCustomHostGalleryHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Forums are not available on ${customHostDisplayName(dio.options.baseUrl)}.',
      );
    }
    if (isWildDreamHost(dio.options.baseUrl)) {
      throw UnsupportedError('Forums are not available on WildDream.');
    }
    if (isSoFurryHost(dio.options.baseUrl)) {
      throw UnsupportedError('Forums are not available on SoFurry.');
    }
    if (isFursuitDbHost(dio.options.baseUrl)) {
      throw UnsupportedError('Forums are not available on db.fursuit.me.');
    }
  }

  Future<Reply> get({required int id, CancelToken? cancelToken}) {
    _throwIfBluesky();
    return dio
        .get('/forum_posts/$id.json', cancelToken: cancelToken)
        .then((response) => E621Reply.fromJson(response.data));
  }

  Future<List<Reply>> page({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    _throwIfBluesky();
    return dio
        .get(
          '/forum_posts.json',
          queryParameters: {'page': page, 'limit': limit, ...?query}.toQuery(),
          cancelToken: cancelToken,
        )
        .then(unwrapRailsArray)
        .then(
          (response) => (response.data as List)
              .map<Reply>((e) => E621Reply.fromJson(e))
              .toList(),
        );
  }

  Future<void> create({required int topicId, required String content}) {
    _throwIfBluesky();
    return dio.post(
      '/forum_posts.json',
      data: FormData.fromMap({
        'forum_post[body]': content,
        'forum_post[topic_id]': topicId,
      }),
    );
  }

  Future<void> update({required int id, required String content}) {
    _throwIfBluesky();
    return dio.patch(
      '/forum_posts/$id.json',
      data: FormData.fromMap({'forum_post[body]': content}),
    );
  }
}
