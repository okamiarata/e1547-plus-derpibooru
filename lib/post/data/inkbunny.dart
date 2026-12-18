/// Inkbunny submission parsing (§209).
///
/// Search results are enriched through `api_submissions.php`
/// in one batch per page: the basic search payload carries no
/// keywords, and the hard prohibited-content rule must see
/// keywords/title/description before anything paints. Detail
/// files become parent + synthetic child posts, like Pixiv
/// multi-page works.
library;

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

final _logger = Logger('Inkbunny');

int? _intOrNull(Object? value) =>
    value is num ? value.round() : int.tryParse(value?.toString() ?? '');

int _int(Object? value) => _intOrNull(value) ?? 0;

bool _truthy(Object? value) =>
    value == true ||
    value == 1 ||
    value == '1' ||
    value == 't' ||
    value == 'true' ||
    value == 'yes';

String? _string(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty || trimmed == 'false' ? null : trimmed;
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const {};
}

List<Map<String, dynamic>> _maps(Object? value) => [
  if (value is List)
    for (final Object? item in value)
      if (item is Map) _map(item),
];

String _tag(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), '_')
    .replaceAll(RegExp(r'[^a-z0-9_()\-]'), '');

String _extensionOf(String? name, String fallback) {
  if (name == null) return fallback;
  final String path =
      Uri.tryParse(name)?.path.toLowerCase() ?? name.toLowerCase();
  final int dot = path.lastIndexOf('.');
  if (dot < 0) return fallback;
  final String ext = path.substring(dot + 1);
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : fallback;
}

String? _publicUrl(Object? value) {
  final String? url = _string(value);
  if (url == null) return null;
  // Private file URLs need the guest sid in the query; the sid
  // is never persisted into cached posts or download links.
  // §256: keep private_files URLs (dropping them painted
  // black/warning tiles); the sid is added at load time
  // from memory, and any sid already in the URL is stripped
  // so it is never persisted in a post/cache/share.
  // §680: custom thumbnails (/thumbnails/) and screens
  // (/files/) also arrive with the search session's sid
  // baked in. Stripping only private_files left that sid
  // persisted in the post/cache; once it expired, tiles
  // stayed hexagon and the force-refresh retry could not
  // help because resolveMediaUrl kept the baked-in sid.
  if (url.contains('/private_files/') ||
      url.contains('/thumbnails/') ||
      url.contains('/files/')) {
    final Uri? uri = Uri.tryParse(url);
    if (uri != null && uri.queryParameters.containsKey('sid')) {
      final Map<String, String> query = {...uri.queryParameters}..remove('sid');
      return Uri(
        scheme: uri.scheme,
        host: uri.host,
        path: uri.path,
        queryParameters: query.isEmpty ? null : query,
      ).toString();
    }
  }
  return url.startsWith('http') ? url : '$inkbunnyBaseUrl$url';
}

DateTime _date(Object? value) {
  final String? text = _string(value);
  if (text == null) return DateTime.fromMillisecondsSinceEpoch(0);
  return DateTime.tryParse(text.replaceFirst(' ', 'T')) ??
      DateTime.fromMillisecondsSinceEpoch(0);
}

String _cleanText(String? raw) {
  if (raw == null) return '';
  return raw
      .replaceAll(RegExp(r'\[/?(?:b|i|u|s|quote|code|center)\]'), '')
      .replaceAllMapped(
        RegExp(r'\[(?:url|img)(?:=[^\]]*)?\]([^\[]*)\[/(?:url|img)\]'),
        (match) => match.group(1) ?? '',
      )
      .trim();
}

/// Inkbunny rating -> app rating. Content tags: 1 General,
/// 2 Nudity, 3 Mild Violence, 4 Sexual, 5 Strong Violence.
/// Sexual/Adult is `e` (hidden while NSFW is off, locally);
/// nudity/violence/Mature is `q`; General is `s`.
Rating inkbunnyRating(Map<String, dynamic> submission) {
  final String name = (_string(submission['rating_name']) ?? '').toLowerCase();
  bool sexual = name == 'adult' || name.contains('sexual');
  bool mature =
      name == 'mature' || name.contains('nudity') || name.contains('violence');
  for (final Map<String, dynamic> rating in _maps(submission['ratings'])) {
    final int tagId = _int(rating['content_tag_id']);
    final String ratingName = (_string(rating['name']) ?? '').toLowerCase();
    if (tagId == 4 || ratingName.contains('sexual')) sexual = true;
    if (tagId == 2 ||
        tagId == 3 ||
        tagId == 5 ||
        ratingName.contains('nudity') ||
        ratingName.contains('violence')) {
      mature = true;
    }
  }
  if (sexual) return Rating.e;
  if (mature) return Rating.q;
  return Rating.s;
}

String _extFor(Map<String, dynamic> submission, Map<String, dynamic> file) {
  final int typeId = _int(submission['submission_type_id']);
  if (typeId == 12) return 'txt';
  final String fallback = switch (typeId) {
    6 || 7 => 'swf',
    8 || 9 => 'mp4',
    10 || 11 => 'mp3',
    _ => 'jpg',
  };
  final String ext = _extensionOf(
    _string(file['file_name']) ?? _string(submission['file_name']),
    fallback,
  );
  // A cover image name must not disguise music/video/Flash as
  // a picture: keep real media extensions, else the type's.
  return switch (typeId) {
    6 || 7 => ext == 'swf' ? ext : fallback,
    8 ||
    9 => const {'mp4', 'webm', 'mov', 'mkv'}.contains(ext) ? ext : fallback,
    10 || 11 =>
      const {'mp3', 'ogg', 'wav', 'flac', 'm4a'}.contains(ext) ? ext : fallback,
    _ => ext,
  };
}

Post _postFromFile(
  Map<String, dynamic> submission,
  Map<String, dynamic> file,
  int page,
  List<int> children,
) {
  final int id = _int(submission['submission_id']);
  // §503: use every documented URL variant. Detail files
  // carry thumbnail_url_* (+ _noncustom when there is no
  // custom thumb); the submission itself carries
  // latest_thumbnail_*/latest_file_url_* for its latest
  // file. Reading only a few fields left preview null on
  // submissions whose custom thumb is absent, so tiles fell
  // back to private screen/full URLs and failed. Preview
  // prefers a public thumbnail over a private one.
  String? firstUrl(List<Object?> values, {bool preferPublic = false}) {
    final List<String> urls = [
      for (final Object? value in values)
        if (_publicUrl(value) != null) _publicUrl(value)!,
    ];
    if (urls.isEmpty) return null;
    if (preferPublic) {
      for (final String url in urls) {
        if (!url.contains('/private_files/')) return url;
      }
    }
    return urls.first;
  }

  final String? preview = firstUrl([
    file['thumbnail_url_medium'],
    file['thumbnail_url_large'],
    file['thumbnail_url_huge'],
    file['thumbnail_url_medium_noncustom'],
    file['thumbnail_url_large_noncustom'],
    file['thumbnail_url_huge_noncustom'],
    submission['thumbnail_url_medium'],
    submission['thumbnail_url_large'],
    submission['thumbnail_url_huge'],
    submission['thumbnail_url_medium_noncustom'],
    submission['thumbnail_url_large_noncustom'],
    submission['thumbnail_url_huge_noncustom'],
    submission['latest_thumbnail_url_medium'],
    submission['latest_thumbnail_url_large'],
    submission['latest_thumbnail_url_huge'],
    submission['latest_thumbnail_url_medium_noncustom'],
    submission['latest_thumbnail_url_large_noncustom'],
    submission['latest_thumbnail_url_huge_noncustom'],
  ], preferPublic: true);
  final String? screen = firstUrl([
    file['file_url_screen'],
    submission['file_url_screen'],
    submission['latest_file_url_screen'],
  ]);
  final String? full = firstUrl([
    file['file_url_full'],
    submission['file_url_full'],
    submission['latest_file_url_full'],
  ]);
  final String? filePreview = firstUrl([
    file['file_url_preview'],
    submission['file_url_preview'],
    submission['latest_file_url_preview'],
  ], preferPublic: true);
  final int typeId = _int(submission['submission_type_id']);
  final bool writing = typeId == 12;
  final List<String> tags = [
    for (final Map<String, dynamic> keyword in _maps(submission['keywords']))
      if (_string(keyword['keyword_name']) != null)
        _tag(keyword['keyword_name'] as String),
    if (_string(submission['type_name']) != null)
      _tag(submission['type_name'] as String),
    if (_string(submission['rating_name']) != null)
      _tag(submission['rating_name'] as String),
  ].where((tag) => tag.isNotEmpty).toSet().toList();
  final String title = _cleanText(_string(submission['title']));
  final String description = _cleanText(_string(submission['description']));
  final String writingText = _cleanText(_string(submission['writing']));
  final String body = [
    if (title.isNotEmpty) title,
    if (description.isNotEmpty) description,
    if (writingText.isNotEmpty) writingText,
  ].join('\n\n');
  final int width = _int(file['full_size_x']);
  final int height = _int(file['full_size_y']);
  return Post(
    id: inkbunnyPagePostId(id, page),
    // Writing posts read from the description body; the file
    // (when public) stays downloadable, the cover previews.
    file: writing ? (full ?? screen ?? preview) : (full ?? screen ?? preview),
    sample: screen ?? filePreview ?? preview ?? full,
    preview: preview ?? filePreview ?? screen,
    width: width > 0 ? width : 400,
    height: height > 0 ? height : 400,
    ext: _extFor(submission, file),
    size: 0,
    variants: null,
    tags: {'general': tags},
    uploaderId: _int(submission['user_id']),
    uploaderName: _string(submission['username']),
    createdAt: _date(submission['create_datetime']),
    updatedAt: _date(submission['last_file_update_datetime']),
    score: _int(submission['views']),
    vote: null,
    isDeleted: _truthy(submission['deleted']),
    rating: inkbunnyRating(submission),
    favCount: _int(submission['favorites_count']),
    isFavorited: false,
    commentCount: _int(submission['comments_count']),
    description: body,
    sources: [inkbunnyPostUrl(id)],
    pools: [
      for (final Map<String, dynamic> pool in _maps(submission['pools']))
        if (_int(pool['pool_id']) > 0) _int(pool['pool_id']),
    ],
    relationships: Relationships(
      parentId: page > 0 ? id : null,
      hasChildren: page == 0 && children.isNotEmpty,
      hasActiveChildren: page == 0 && children.isNotEmpty,
      children: page == 0 ? children : const [],
    ),
  );
}

/// Parent + child posts of one detail submission, or empty
/// when it is deleted/hidden/guest-blocked/unparseable.
List<Post> inkbunnyPostsFromSubmission(Map<String, dynamic> submission) {
  try {
    final int id = _int(submission['submission_id']);
    if (id <= 0) return const [];
    if (_truthy(submission['deleted']) ||
        _truthy(submission['hidden']) ||
        _truthy(submission['guest_block'])) {
      return const [];
    }
    List<Map<String, dynamic>> files =
        _maps(
          submission['files'],
        ).where((file) => !_truthy(file['deleted'])).toList()..sort(
          (a, b) => _int(
            a['submission_file_order'],
          ).compareTo(_int(b['submission_file_order'])),
        );
    if (files.isEmpty) files = [submission];
    final List<int> children = [
      for (int page = 1; page < files.length; page++)
        inkbunnyPagePostId(id, page),
    ];
    return [
      for (int page = 0; page < files.length; page++)
        _postFromFile(submission, files[page], page, children),
    ];
  } on Object catch (e) {
    _logger.debug('Skipping unparseable Inkbunny submission', {'error': e});
    return const [];
  }
}

/// Detail posts for [ids], in [ids] order (parent posts only;
/// children ride in relationships and resolve through get).
Future<List<Post>> inkbunnyDetailPosts(
  InkbunnyGuestSession session,
  List<int> ids, {
  CancelToken? cancelToken,
}) async {
  if (ids.isEmpty) return const [];
  final Map<int, Post> byId = {};
  for (int start = 0; start < ids.length; start += 30) {
    final List<int> chunk = ids.skip(start).take(30).toList();
    final Map<String, dynamic> data = await session.call(
      'api_submissions.php',
      query: {
        'submission_ids': chunk.join(','),
        'show_description': 'yes',
        'show_writing': 'yes',
        'show_pools': 'yes',
        'output_mode': 'json',
      },
      cancelToken: cancelToken,
    );
    for (final Map<String, dynamic> submission in _maps(data['submissions'])) {
      final List<Post> posts = inkbunnyPostsFromSubmission(submission);
      if (posts.isNotEmpty) {
        byId[_int(submission['submission_id'])] = posts.first;
      }
    }
  }
  return [
    for (final int id in ids)
      if (byId[id] != null) byId[id]!,
  ];
}

/// Parent + children of one submission.
Future<List<Post>> inkbunnySubmissionPosts(
  InkbunnyGuestSession session,
  int id, {
  CancelToken? cancelToken,
}) async {
  final Map<String, dynamic> data = await session.call(
    'api_submissions.php',
    query: {
      'submission_ids': '$id',
      'show_description': 'yes',
      'show_writing': 'yes',
      'show_pools': 'yes',
      'output_mode': 'json',
    },
    cancelToken: cancelToken,
  );
  for (final Map<String, dynamic> submission in _maps(data['submissions'])) {
    if (_int(submission['submission_id']) == id) {
      final List<Post> posts = inkbunnyPostsFromSubmission(submission);
      if (posts.isNotEmpty) return posts;
    }
  }
  throw const InkbunnyException(
    'That Inkbunny submission is unavailable to guests '
    '(deleted, hidden or guest-blocked).',
  );
}

typedef InkbunnySearchPage = ({List<Post> posts, String? rid, int pagesCount});

/// One search page, enriched with detail keywords before any
/// post is returned. [rid] pages an existing result set.
Future<InkbunnySearchPage> inkbunnySearchPage(
  InkbunnyGuestSession session,
  InkbunnySearchQuery query, {
  required int page,
  required int limit,
  String? rid,
  CancelToken? cancelToken,
}) async {
  final Map<String, dynamic> data = await session.call(
    'api_search.php',
    query: {
      'output_mode': 'json',
      'page': page,
      'submissions_per_page': limit.clamp(1, 100),
      'get_rid': 'yes',
      if (rid != null) 'rid': rid,
      if (rid == null) ...{
        if (query.text.isNotEmpty) 'text': query.text,
        'string_join_type': query.exactPhrase ? 'exact' : 'and',
        'keywords': 'yes',
        // §335 HAR web search matches title+description too.
        'title': 'yes',
        'description': 'yes',
        if (query.username != null) 'username': query.username,
        if (query.poolId != null) 'pool_id': query.poolId,
        if (query.favsUserId != null) 'favs_user_id': query.favsUserId,
        // §335 Post Updates on the signed API session.
        if (query.unread) 'unread_submissions': 'yes',
        if (query.types.isNotEmpty) 'type': query.types.join(','),
        'orderby': query.orderBy,
        'scraps': query.scraps,
      },
    },
    cancelToken: cancelToken,
  );
  final List<int> ids = [
    for (final Map<String, dynamic> submission in _maps(data['submissions']))
      if (_int(submission['submission_id']) > 0 &&
          !_truthy(submission['hidden']) &&
          !_truthy(submission['deleted']) &&
          !_truthy(submission['guest_block']))
        _int(submission['submission_id']),
  ];
  final List<Post> posts = await inkbunnyDetailPosts(
    session,
    ids,
    cancelToken: cancelToken,
  );
  return (
    posts: posts,
    rid: _string(data['rid']) ?? rid,
    pagesCount: _int(data['pages_count']),
  );
}

/// Fetches the post an Inkbunny link points at as guest, for
/// the shared References/tag-sync/template paths. Returns
/// `null` when the link is not an Inkbunny post link or the
/// post is in the hard prohibited category.
Future<Post?> fetchInkbunnyPostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
}) async {
  final InkbunnyLink? parsed = parseInkbunnyLink(link);
  if (parsed == null || parsed.kind != 'post' || parsed.postId == null) {
    return null;
  }
  final List<Post> posts = await inkbunnySubmissionPosts(
    InkbunnyGuestSession(dio),
    parsed.postId!,
    cancelToken: cancelToken,
  );
  if (posts.isEmpty) return null;
  final Post post = posts.first;
  if (postIsProhibited(host: inkbunnyBaseUrl, post: post)) return null;
  return post;
}
