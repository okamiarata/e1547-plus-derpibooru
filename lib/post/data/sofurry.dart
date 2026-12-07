/// SoFurry submission parsing (guest site JSON).
///
/// List reads (`/api/profile?handle=…&tab=gallery|likes|folder`)
/// answer `{submissions: {data: [...], hasNextPage: bool}}`;
/// the detail (`/s/<id>.data`) answers a Remix/devalue-packed
/// payload that [soFurryUnpack] expands before the submission
/// object is located. Shapes follow the gallery-dl extractor's
/// verified fields: `id`, `title`, `description` (HTML),
/// `type`, `rating`, `privacy`, `publishedAt`, `tags`, `likes`,
/// `views`, `author {handle, username, avatarUrl}`, `thumbUrl`,
/// `coverUrl`, `folders [{id, name, prev, next}]` and
/// `content [{displayUrl, extension, meta {width, height,
/// wordCount}}]`.
///
/// Writing submissions (Short Story / Book) map like any other
/// post: cover as preview, text found in the payload in the
/// description, and the canonical link as source. That is the
/// Writing import for this build — no fanfic/story system yet.
/// Multi-file submissions become a parent plus one child post
/// per extra file. Adult submissions are hidden from guests by
/// the site (404); nothing here bypasses rating or privacy, and
/// the download endpoint is never used to dodge
/// `allowDownloads`.
library;

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('SoFurry');

int? _intOrNull(Object? value) =>
    value is num ? value.round() : int.tryParse(value?.toString() ?? '');

int _int(Object? value) => _intOrNull(value) ?? 0;

String? _string(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const {};
}

List<Object?> _list(Object? value) => value is List ? value : const [];

String _extensionOf(String? url, String fallback) {
  if (url == null) return fallback;
  final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot < 0) return fallback;
  final String ext = path.substring(dot + 1);
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : fallback;
}

String _htmlToText(String? html) {
  if (html == null || html.trim().isEmpty) return '';
  final String withBreaks = html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n\n');
  return parse(withBreaks).body?.text.trim() ?? '';
}

DateTime _date(Object? value) {
  if (value is num) {
    // Seconds or milliseconds since epoch.
    final int ms = value > 100000000000
        ? value.round()
        : (value * 1000).round();
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }
  return DateTime.tryParse(value?.toString() ?? '') ??
      DateTime.fromMillisecondsSinceEpoch(0);
}

Rating _rating(Object? value) => switch (soFurryRatingName(value)) {
  'q' => Rating.q,
  'e' => Rating.e,
  _ => Rating.s,
};

List<String> _tags(Object? value) {
  final List<String> tags = [];
  for (final Object? item in _list(value)) {
    final String? raw = item is Map
        ? _string(item['name']) ?? _string(item['tag'])
        : _string(item?.toString());
    if (raw == null) continue;
    final String tag = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_');
    if (tag.isNotEmpty && !tags.contains(tag)) tags.add(tag);
  }
  return tags;
}

/// Expands a Remix/devalue-packed payload: an array whose
/// values reference each other by index (numbers are indices,
/// `-1` is undefined, `["Date", iso]` and friends are typed
/// wrappers). Plain objects/arrays pass through recursively.
/// Cycles are cut by returning `null` on a revisit.
Object? soFurryUnpack(Object? data) {
  if (data is List &&
      data.isNotEmpty &&
      (data.first is Map || data.first is List || data.first is num)) {
    // Heuristic: a devalue payload's root references indices.
    // Only treat it as packed when some nested value is an
    // in-range index number inside a map/list.
    if (_looksPacked(data)) return _unpackPacked(data);
  }
  return data;
}

bool _looksPacked(List<Object?> data) {
  bool scan(Object? value, int depth) {
    if (depth > 6) return false;
    if (value is Map) {
      return value.values.any(
        (item) =>
            (item is num && item >= -1 && item < data.length) ||
            scan(item, depth + 1),
      );
    }
    if (value is List) {
      return value.any(
        (item) =>
            (item is num && item >= -1 && item < data.length) ||
            scan(item, depth + 1),
      );
    }
    return false;
  }

  return scan(data.first, 0);
}

Object? _unpackPacked(List<Object?> data) {
  final Set<int> visiting = {};
  late final Object? Function(Object?, {bool topLevel}) resolveValue;
  Object? resolveIndex(int index) {
    if (index < 0 || index >= data.length) return null;
    if (!visiting.add(index)) return null;
    final Object? resolved = resolveValue(data[index], topLevel: true);
    visiting.remove(index);
    return resolved;
  }

  resolveValue = (Object? value, {bool topLevel = false}) {
    if (value is num && !topLevel) {
      // Inside a packed structure a number is an index, unless
      // it cannot be one (out of range / fractional).
      if (value == value.roundToDouble() &&
          value >= -1 &&
          value < data.length) {
        return resolveIndex(value.round());
      }
      return value;
    }
    if (value is Map) {
      return value.map(
        (key, item) => MapEntry(key.toString(), resolveValue(item)),
      );
    }
    if (value is List) {
      if (value.isNotEmpty && value.first is String) {
        // Typed wrappers: ["Date", iso], ["Set", [...]], etc.
        final String kind = value.first as String;
        if (kind == 'Date' && value.length > 1) return value[1];
        if ((kind == 'Set' || kind == 'Array') && value.length > 1) {
          return resolveValue(value[1]);
        }
      }
      return value.map(resolveValue).toList();
    }
    return value;
  };

  return resolveIndex(0);
}

/// Finds the submission object inside an unpacked detail
/// payload: the map carrying an `id` plus submission fields
/// (`title`/`content`/`author`), preferring one whose id
/// matches [submissionId] when given.
Map<String, dynamic>? soFurrySubmissionFromPayload(
  Object? payload, {
  String? submissionId,
}) {
  Map<String, dynamic>? best;
  int bestScore = -1;
  void visit(Object? value, int depth) {
    if (depth > 12) return;
    if (value is Map) {
      final Map<String, dynamic> map = _map(value);
      final String? id = map['id']?.toString();
      int score = 0;
      if (id != null && id.isNotEmpty) score++;
      if (map.containsKey('title')) score++;
      if (map.containsKey('content')) score += 2;
      if (map.containsKey('author')) score += 2;
      if (map.containsKey('rating')) score++;
      if (map.containsKey('thumbUrl') || map.containsKey('coverUrl')) score++;
      if (submissionId != null && id == submissionId) score += 10;
      if (score >= 4 && score > bestScore) {
        best = map;
        bestScore = score;
      }
      for (final Object? item in map.values) {
        visit(item, depth + 1);
      }
    } else if (value is List) {
      for (final Object? item in value) {
        visit(item, depth + 1);
      }
    }
  }

  visit(soFurryUnpack(payload), 0);
  return best;
}

/// One parsed profile list page: the posts on it and whether a
/// next page exists.
({List<Post> posts, bool hasNextPage}) soFurryListPageFromJson(Object? data) {
  final Map<String, dynamic> root = _map(soFurryUnpack(data));
  final Map<String, dynamic> submissions = _map(root['submissions']);
  final List<Object?> items = submissions.isNotEmpty
      ? _list(submissions['data'])
      : root['data'] is List
      ? _list(root['data'])
      : data is List
      ? data
      : const [];
  final bool hasNextPage =
      submissions['hasNextPage'] == true || root['hasNextPage'] == true;
  final List<Post> posts = [];
  for (final Object? item in items) {
    final Post? post = soFurryPostFromItem(_map(item));
    if (post != null) posts.add(post);
  }
  return (posts: posts, hasNextPage: hasNextPage);
}

/// Whether [post] is a list partial (detail not fetched yet):
/// list posts carry no folder pools, detail posts always do.
bool isSoFurryPartialPost(Post post) => post.pools == null;

/// One parsed list item, or `null` when it cannot be parsed.
/// The title rides in `description` until the detail fills in
/// the body (the model has no title field).
Post? soFurryPostFromItem(Map<String, dynamic> item) {
  try {
    final String? submissionId = item['id']?.toString().trim();
    if (submissionId == null || submissionId.isEmpty) return null;
    final Map<String, dynamic> author = _map(item['author']);
    final String? handle =
        _string(author['handle']) ?? _string(item['authorHandle']);
    final List<Object?> content = _list(item['content']);
    final Map<String, dynamic> first = content.isEmpty
        ? const {}
        : _map(content.first);
    final String? display =
        _string(first['displayUrl']) ?? _string(item['displayUrl']);
    final String? cover = _string(item['coverUrl']);
    final String? thumb = _string(item['thumbUrl']) ?? cover ?? display;
    final bool writing = soFurryIsWriting(item['type'], item['category']);
    final Map<String, dynamic> meta = _map(first['meta']);
    registerSoFurryPostRef(SoFurryPostRef(submissionId: submissionId));
    return Post(
      id: soFurryPostId(submissionId),
      file: display ?? cover ?? thumb,
      sample: cover ?? display ?? thumb,
      preview: thumb,
      width: _intOrNull(meta['width']) ?? 400,
      height: _intOrNull(meta['height']) ?? 400,
      ext: writing
          ? 'txt'
          : _extensionOf(
              display ?? cover,
              _string(first['extension']) ?? 'png',
            ),
      size: 0,
      variants: null,
      tags: {'general': _tags(item['tags'])},
      uploaderId: handle == null ? 0 : soFurryUserId(handle),
      uploaderName: handle,
      createdAt: _date(item['publishedAt'] ?? item['createdAt']),
      updatedAt: null,
      score: 0,
      vote: null,
      isDeleted: false,
      rating: _rating(item['rating']),
      favCount: _int(item['likes'] ?? item['likeCount']),
      isFavorited: false,
      commentCount: _int(item['comments'] ?? item['commentCount']),
      description: _string(item['title']) ?? '',
      sources: [
        soFurryPostUrl(submissionId),
        if (handle != null) soFurryUserUrl(handle),
      ],
      // Null pools mark the list partial (see isSoFurryPartialPost).
      pools: null,
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable SoFurry item', {'error': e});
    return null;
  }
}

/// Every post of one submission detail: the parent plus one
/// child per extra content file, merged onto the cached
/// [listPost] when given (its thumbnail survives).
///
/// Throws [SoFurryException] when the payload carries no
/// submission (deleted, Adult/private hidden from this reader,
/// or a block page).
List<Post> soFurryPostsFromDetail(
  Object? payload, {
  String? submissionId,
  Post? listPost,
}) {
  final Map<String, dynamic>? submission = soFurrySubmissionFromPayload(
    payload,
    submissionId: submissionId,
  );
  if (submission == null) {
    throw const SoFurryException(
      'That SoFurry submission is unavailable (deleted, private, '
      'or Adult content hidden from guests). Sign in with a '
      'Personal Access Token and check the submission on SoFurry.',
    );
  }
  final String id = submission['id']?.toString().trim() ?? submissionId ?? '';
  if (id.isEmpty) {
    throw const SoFurryException(
      'That SoFurry submission is unavailable (deleted, private, '
      'or Adult content hidden from guests).',
    );
  }
  final Map<String, dynamic> author = _map(submission['author']);
  final String? handle = _string(author['handle']) ?? listPost?.uploaderName;
  final bool writing = soFurryIsWriting(
    submission['type'],
    submission['category'],
  );
  final String title = _string(submission['title']) ?? '';
  final String body = _htmlToText(_string(submission['description']));
  final List<Object?> content = _list(submission['content']);
  final List<Map<String, dynamic>> files = [
    for (final Object? item in content) _map(item),
  ];
  final List<Map<String, dynamic>> folders = [
    for (final Object? item in _list(submission['folders'])) _map(item),
  ];
  final List<int> poolIds = [
    for (final Map<String, dynamic> folder in folders)
      if (folder['id'] != null) soFurryChildPostId('folder:${folder['id']}', 0),
  ];

  String writingText(Map<String, dynamic> file) {
    for (final String key in const ['text', 'body', 'content', 'html']) {
      final String? value = _string(file[key]);
      if (value != null) return _htmlToText(value);
    }
    return '';
  }

  final List<Post> posts = [];
  final int fileCount = files.isEmpty ? 1 : files.length;
  final List<int> childIds = [
    for (int i = 1; i < fileCount; i++) soFurryChildPostId(id, i),
  ];
  for (int index = 0; index < fileCount; index++) {
    final Map<String, dynamic> file = files.isEmpty ? const {} : files[index];
    final Map<String, dynamic> meta = _map(file['meta']);
    final String? display = _string(file['displayUrl']);
    final String? cover = _string(submission['coverUrl']);
    final String? thumb = _string(submission['thumbUrl']) ?? cover;
    final String text = writing ? writingText(file) : '';
    final int? wordCount = _intOrNull(meta['wordCount']);
    final String fileTitle = _string(file['title']) ?? '';
    final String writingNote =
        'Writing submission on SoFurry'
        '${wordCount == null ? '' : ' ($wordCount words)'}'
        ' — the full text opens from the source link.';
    final String folderNote = folders.isEmpty
        ? ''
        : 'Folder: ${folders.map((f) => _string(f['name']) ?? f['id']).join(', ')}'
              ' — search folder:${handle ?? '<handle>'}'
              '/${folders.first['id']} to open it.';
    final List<String> descriptionParts = [
      if (title.isNotEmpty) title,
      if (fileTitle.isNotEmpty && fileTitle != title) fileTitle,
      if (body.isNotEmpty && body != title) body,
      if (text.isNotEmpty) text,
      if (writing && text.isEmpty) writingNote,
      if (folders.isNotEmpty) folderNote,
    ];
    registerSoFurryPostRef(
      SoFurryPostRef(submissionId: id, contentIndex: index),
    );
    posts.add(
      Post(
        id: index == 0 ? soFurryPostId(id) : soFurryChildPostId(id, index),
        file: display ?? cover ?? thumb ?? listPost?.file,
        sample: cover ?? display ?? thumb ?? listPost?.sample,
        preview: listPost?.preview ?? thumb ?? cover ?? display,
        width: _intOrNull(meta['width']) ?? listPost?.width ?? 400,
        height: _intOrNull(meta['height']) ?? listPost?.height ?? 400,
        ext: writing
            ? 'txt'
            : _extensionOf(
                display ?? cover,
                _string(file['extension']) ?? listPost?.ext ?? 'png',
              ),
        size: 0,
        variants: null,
        tags: {'general': _tags(submission['tags'])},
        uploaderId: handle == null ? 0 : soFurryUserId(handle),
        uploaderName: handle,
        createdAt: _date(submission['publishedAt'] ?? submission['createdAt']),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: _rating(submission['rating']),
        favCount: _int(submission['likes'] ?? submission['likeCount']),
        isFavorited: false,
        commentCount: _int(
          submission['comments'] ?? submission['commentCount'],
        ),
        description: descriptionParts.join('\n\n'),
        sources: [
          soFurryPostUrl(id),
          if (handle != null) soFurryUserUrl(handle),
        ],
        pools: poolIds,
        relationships: Relationships(
          parentId: index == 0 ? null : soFurryPostId(id),
          hasChildren: index == 0 && childIds.isNotEmpty,
          hasActiveChildren: index == 0 ? childIds.isNotEmpty : null,
          children: index == 0 ? childIds : const [],
        ),
      ),
    );
  }
  return posts;
}

/// A minimal SoFurry user from a profile payload, or `null`
/// when no profile object is found.
User? soFurryUserFromPayload(Object? payload, {required String handle}) {
  Map<String, dynamic>? found;
  void visit(Object? value, int depth) {
    if (found != null || depth > 10) return;
    if (value is Map) {
      final Map<String, dynamic> map = _map(value);
      final String? mapHandle = _string(map['handle']);
      if (mapHandle != null &&
          mapHandle.toLowerCase() == handle.toLowerCase() &&
          (map.containsKey('avatarUrl') ||
              map.containsKey('username') ||
              map.containsKey('headerUrl'))) {
        found = map;
        return;
      }
      for (final Object? item in map.values) {
        visit(item, depth + 1);
      }
    } else if (value is List) {
      for (final Object? item in value) {
        visit(item, depth + 1);
      }
    }
  }

  visit(soFurryUnpack(payload), 0);
  final Map<String, dynamic>? profile = found;
  if (profile == null) return null;
  return User(
    id: soFurryUserId(handle),
    name: handle,
    avatarId: null,
    avatarUrl: _string(profile['avatarUrl']),
    about: UserAbout(
      bio: _htmlToText(_string(profile['bio'] ?? profile['description'])),
      comission: profile['commissionsOpen'] == true ? 'open' : null,
    ),
    stats: UserStats(
      createdAt: null,
      levelString: _string(profile['username']),
      favoriteCount: _intOrNull(profile['likes'] ?? profile['likeCount']),
      postUpdateCount: null,
      postUploadCount: _intOrNull(
        profile['submissions'] ?? profile['submissionCount'],
      ),
      forumPostCount: null,
      commentCount: null,
      poolUpdateCount: null,
      artistUpdateCount: null,
      wikiUpdateCount: null,
      noteUpdateCount: null,
      uploadKarma: null,
      uploadSlots: null,
      positiveFeedbackCount: null,
      neutralFeedbackCount: null,
      negativeFeedbackCount: null,
    ),
  );
}

/// One guest JSON GET against sofurry.com, with readable
/// errors. When [session] exists and the guest read is refused
/// (401/403/404 — Adult/private hiding), the read is retried
/// once with the PAT/OAuth Bearer; whether that unlocks the
/// content is SoFurry's call, never promised.
Future<Object?> soFurryJsonGet(
  Dio dio,
  String url, {
  Map<String, dynamic>? queryParameters,
  SoFurrySession? session,
  CancelToken? cancelToken,
}) async {
  Future<Object?> attempt(String? bearerToken) async {
    final Response response = await dio.get(
      url,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      options: Options(
        headers: {
          'Accept': 'application/json',
          if (bearerToken != null) 'Authorization': 'Bearer $bearerToken',
        },
        validateStatus: (status) => status != null && status < 500,
      ),
    );
    final int status = response.statusCode ?? 200;
    if (status >= 400) throw _soFurryStatusError(status);
    return response.data;
  }

  try {
    return await attempt(null);
  } on SoFurryException catch (e) {
    final String? bearer = session?.bearerToken;
    if (bearer != null &&
        (e.statusCode == 401 || e.statusCode == 403 || e.statusCode == 404)) {
      return attempt(bearer);
    }
    rethrow;
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    if (status != null) throw _soFurryStatusError(status);
    throw SoFurryException(
      'Could not reach SoFurry: ${e.message ?? e.type.name}. '
      '$soFurryUnavailableHelp',
    );
  }
}

SoFurryException _soFurryStatusError(int status) => switch (status) {
  404 => const SoFurryException(
    'SoFurry could not find that submission or user (404). '
    'Adult and private content is hidden from guests.',
    statusCode: 404,
  ),
  401 || 403 => SoFurryException(
    'SoFurry refused this guest request (HTTP $status). '
    'Adult content needs a signed-in account on SoFurry; '
    'sign in with a Personal Access Token and try again.',
    statusCode: status,
  ),
  429 => const SoFurryException(
    'SoFurry rate-limited the request (HTTP 429). '
    'Wait a bit and try again.',
    statusCode: 429,
  ),
  _ => SoFurryException(
    'SoFurry answered with HTTP $status. $soFurryUnavailableHelp',
    statusCode: status,
  ),
};

/// Fetches the submission a SoFurry link points at as guest,
/// for the shared References/tag-sync/template paths (the
/// Writing import). Returns `null` when the link is not a
/// SoFurry submission link.
Future<Post?> fetchSoFurryPostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
}) async {
  final SoFurryLink? parsed = parseSoFurryLink(link);
  if (parsed == null || parsed.kind != 'post' || parsed.submissionId == null) {
    return null;
  }
  final Object? payload = await soFurryJsonGet(
    dio,
    '$soFurryBaseUrl/s/${parsed.submissionId}.data',
    cancelToken: cancelToken,
  );
  return soFurryPostsFromDetail(
    payload,
    submissionId: parsed.submissionId,
  ).first;
}
