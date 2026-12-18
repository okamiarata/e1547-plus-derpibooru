import 'package:dio/dio.dart';
import 'package:e1547/flag/flag.dart';
import 'package:e1547/shared/shared.dart';

class FlagClient {
  FlagClient({required this.dio});

  final Dio dio;

  Future<List<PostFlag>> page({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    if (isBlueskyHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on Bluesky.');
    }
    if (isPixivHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on Pixiv.');
    }
    if (isRedditHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on Reddit.');
    }
    if (isAnthroArtHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on anthro.art.');
    }
    if (isInkbunnyHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on Inkbunny.');
    }
    if (isRule34Host(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on Rule34 (Kurosearch).');
    }
    if (isReadOnlyCustomHostGalleryHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Flags are not available on ${customHostDisplayName(dio.options.baseUrl)}.',
      );
    }
    if (isWildDreamHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on WildDream.');
    }
    if (isSoFurryHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on SoFurry.');
    }
    if (isFursuitDbHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on db.fursuit.me.');
    }
    return dio
        .get(
          '/post_flags.json',
          queryParameters: {'page': page, 'limit': limit, ...?query},
          cancelToken: cancelToken,
        )
        .then(unwrapRailsArray)
        .then(
          (response) => (response.data as List)
              .map<PostFlag>(E621PostFlag.fromJson)
              .toList(),
        );
  }

  Future<void> create(int postId, String flag, {int? parent}) {
    if (isBlueskyHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on Bluesky.');
    }
    if (isPixivHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on Pixiv.');
    }
    if (isRedditHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on Reddit.');
    }
    if (isAnthroArtHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on anthro.art.');
    }
    if (isInkbunnyHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on Inkbunny.');
    }
    if (isRule34Host(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on Rule34 (Kurosearch).');
    }
    if (isReadOnlyCustomHostGalleryHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Flags are not available on ${customHostDisplayName(dio.options.baseUrl)}.',
      );
    }
    if (isWildDreamHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on WildDream.');
    }
    if (isSoFurryHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on SoFurry.');
    }
    if (isFursuitDbHost(dio.options.baseUrl)) {
      throw UnsupportedError('Flags are not available on db.fursuit.me.');
    }
    return dio.post(
      '/post_flags.json',
      queryParameters: {
        'post_flag[post_id]': postId,
        'post_flag[reason_name]': flag,
        if (flag == 'inferior' && parent != null)
          'post_flag[parent_id]': parent,
      },
    );
  }
}
