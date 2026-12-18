import 'package:dio/dio.dart';
import 'package:e1547/post/data/post.dart';
import 'package:e1547/post/data/prohibited_content.dart';
import 'package:e1547/shared/shared.dart';

/// Rule34 (r34-react) post adapter (§210): official
/// rule34.xxx dapi JSON with the user's own api_key/user_id.
/// Read-only: no votes, favorites or comments are written.

int _int(Object? value) =>
    value is int ? value : int.tryParse('${value ?? ''}') ?? 0;

String? _string(Object? value) {
  final String text = '${value ?? ''}'.trim();
  return text.isEmpty || text == 'null' ? null : text;
}

Rating rule34Rating(Object? value) => switch ('$value'.toLowerCase()) {
  'explicit' || 'e' => Rating.e,
  'questionable' || 'q' => Rating.q,
  _ => Rating.s,
};

String _extOf(String? url, String fallback) {
  final String name = (url ?? '').split('?').first.toLowerCase();
  final int dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return fallback;
  final String ext = name.substring(dot + 1);
  return ext.length <= 5 ? ext : fallback;
}

Post rule34PostFromJson(Map<String, dynamic> json) {
  final int id = _int(json['id']);
  final String? file = _string(json['file_url']);
  final String? sample = _string(json['sample_url']) ?? file;
  final String? preview = _string(json['preview_url']) ?? sample;
  final List<String> tags = (_string(json['tags']) ?? '')
      .split(RegExp(r'\s+'))
      .where((tag) => tag.isNotEmpty)
      .toList();
  final int parentId = _int(json['parent_id']);
  final String? source = _string(json['source']);
  return Post(
    id: id,
    file: file,
    sample: sample,
    preview: preview,
    width: _int(json['width']),
    height: _int(json['height']),
    ext: _extOf(file, 'jpg'),
    size: 0,
    variants: null,
    tags: {'general': tags},
    uploaderId: _int(json['creator_id']),
    uploaderName: _string(json['owner']),
    createdAt:
        DateTime.tryParse(_string(json['created_at']) ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(_int(json['change']) * 1000),
    updatedAt: null,
    score: _int(json['score']),
    vote: null,
    isDeleted: false,
    rating: rule34Rating(json['rating']),
    favCount: 0,
    isFavorited: false,
    commentCount: _int(json['comment_count']),
    description: '',
    sources: [
      rule34PostUrl(id),
      if (source != null && source.startsWith('http')) source,
    ],
    pools: null,
    relationships: Relationships(
      parentId: parentId > 0 ? parentId : null,
      hasChildren: '${json['has_children']}' == 'true',
      hasActiveChildren: null,
      children: const [],
    ),
  );
}

Future<List<Post>> rule34Search({
  required Dio dio,
  required String? userId,
  required String? apiKey,
  required String tags,
  required int page,
  required int limit,
  CancelToken? cancelToken,
}) async {
  if (userId == null ||
      userId.trim().isEmpty ||
      apiKey == null ||
      apiKey.trim().isEmpty) {
    throw const Rule34Exception(rule34GuestExplanation);
  }
  final Response response;
  try {
    response = await dio.get(
      '$rule34ApiBaseUrl/index.php',
      queryParameters: {
        'page': 'dapi',
        's': 'post',
        'q': 'index',
        'json': 1,
        'limit': limit.clamp(1, 1000),
        'pid': page - 1,
        if (tags.trim().isNotEmpty) 'tags': tags.trim(),
        'api_key': apiKey.trim(),
        'user_id': userId.trim(),
      },
      cancelToken: cancelToken,
    );
  } on DioException catch (e) {
    throw Rule34Exception(
      e.response?.statusCode == 401 || e.response?.statusCode == 403
          ? 'Rule34 rejected the API key. Check the user_id '
                'and api_key in Edit account; use exactly one '
                'key per account.'
          : 'Rule34 did not answer the search.',
      statusCode: e.response?.statusCode,
    );
  }
  final Object? data = response.data;
  if (data is String && data.trim().isNotEmpty) {
    // The API answers refusals as plain text with HTTP 200.
    throw Rule34Exception(
      data.toLowerCase().contains('api')
          ? 'Rule34 rejected the API key. Check the user_id '
                'and api_key in Edit account.'
          : 'Rule34 did not answer the search.',
    );
  }
  final List<dynamic> rows = data is List
      ? data
      : data is Map && data['post'] is List
      ? data['post'] as List
      : const [];
  return [
    for (final Object? row in rows)
      if (row is Map) rule34PostFromJson(Map<String, dynamic>.from(row)),
  ];
}

/// §681: validates a manually typed Rule34 pair against
/// the official API (one post) before it may save.
/// Returns null when the pair works, otherwise the honest
/// reason. The fetched post is discarded; nothing is
/// stored here and the pair never leaves the device
/// except to api.rule34.xxx itself.
Future<String?> validateRule34Credentials(
  ({String userId, String apiKey}) credentials,
) async {
  try {
    await rule34Search(
      dio: Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(seconds: 20),
        ),
      ),
      userId: credentials.userId,
      apiKey: credentials.apiKey,
      tags: '',
      page: 1,
      limit: 1,
    );
    return null;
  } on Rule34Exception catch (e) {
    return e.message;
  } on Object {
    return 'Rule34 did not answer. Check your connection '
        'and tap the check again; nothing was saved.';
  }
}

/// Fetches the post a rule34.xxx link points at, for the
/// shared References/tag-sync/template paths. Needs the
/// user's own credentials, so without them it returns null
/// and the caller reports the post unavailable.
Future<Post?> fetchRule34PostByLink(
  Dio dio,
  String link, {
  String? userId,
  String? apiKey,
  CancelToken? cancelToken,
}) async {
  final Rule34Link? parsed = parseRule34Link(link);
  if (parsed == null || parsed.kind != 'post' || parsed.postId == null) {
    return null;
  }
  if (userId == null || apiKey == null) return null;
  final List<Post> posts = await rule34Search(
    dio: dio,
    userId: userId,
    apiKey: apiKey,
    tags: 'id:${parsed.postId}',
    page: 1,
    limit: 1,
    cancelToken: cancelToken,
  );
  if (posts.isEmpty) return null;
  final Post post = posts.first;
  if (postIsProhibited(host: rule34BaseUrl, post: post)) return null;
  return post;
}
