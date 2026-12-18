import 'package:e1547/post/post.dart';

/// §678 Yerf VCL (Okami 2026-12-18): https://vcl.yerf.org
/// is an img-booru with a documented read-only JSON API
/// (`/api/v1`, verified live from the VM 2026-12-18):
/// anonymous guest reads work for every endpoint except
/// `/me` at a lower quota, and an optional own API key
/// (Account → API Keys, permission-gated on the site)
/// sent as `Authorization: Bearer …` raises the quota.
/// The API only reads — favoriting, voting, commenting
/// and uploading still happen on the site — so the source
/// is read-only in the app and stays out of Submit.
/// §680: the site does have login — embedded sign-in
/// opens `/account/api-keys` (the site redirects to
/// `/login` first) so the user can create a key inside
/// the app; the API never reads the login cookie, so
/// favoriting/voting/uploading still happen on the
/// site and no website session is stored. Reading
/// favourites is verified: `fav:<username>` is a
/// documented search metatag.
/// Every request names the tool in its User-Agent, as the
/// API requires. Ratings are safe/questionable/explicit/
/// unrated; NSFW off keeps safe only (server-side
/// `rating:s`, like e621) and the shared prohibited
/// filter hard-blocks sexual-minor signals.
const String yerfVclBaseUrl = 'https://vcl.yerf.org';

const String yerfVclUserAgent = 'FluffyHoofs/1.0 (by okamiarata)';

class YerfVclException implements Exception {
  const YerfVclException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Username of the key owner from a `/api/v1/me` answer
/// (`{"user": {"username": …}}`), used to correct the
/// typed username when a key is validated at save.
String? yerfVclMeUsername(Object? data) {
  if (data is Map && data['user'] is Map) {
    final String username = '${(data['user'] as Map)['username'] ?? ''}'.trim();
    if (username.isNotEmpty) return username;
  }
  return null;
}

/// Honest message from an API error body
/// (`{"error": {"code", "message"}}`), never a raw dump.
String yerfVclErrorMessage(Object? data, int? status) {
  if (data is Map && data['error'] is Map) {
    final Map error = data['error'] as Map;
    final String message = '${error['message'] ?? ''}'.trim();
    if (message.isNotEmpty) return 'Yerf VCL: $message';
  }
  if (status == 429 || status == 503) {
    return 'Yerf VCL is rate-limiting or busy right now. '
        'Wait a moment and try again, or add your own API '
        'key in Edit account for a higher quota.';
  }
  if (status == 401 || status == 403) {
    return 'Yerf VCL refused the API key. Check it in Edit '
        'account, or clear it to browse as guest.';
  }
  return 'Yerf VCL did not answer'
      '${status == null ? '' : ' (HTTP $status)'}. '
      'Check your connection and try again.';
}

/// Translates an app tag query into the site's search
/// language (verified live 2026-12-18): plain tags,
/// `-exclusions`, `artist:<name>` and `rating:`/`type:`/
/// `id:`/`parent:`/`fav:` metatags pass through
/// (`favoritedby:` maps to `fav:`); `user:` and
/// `uploader:` mean the artist here (the uploader is the
/// archive importer, not the artist); app order names map
/// to the site's (`id`→oldest, `id_desc`/`rank`→newest/
/// score, score/favcount pass).
String yerfVclSearchQuery(String tags) {
  const Map<String, String> orders = {
    'id': 'oldest',
    'id_desc': 'newest',
    'rank': 'score',
    'created_at': 'created',
    'created_at_asc': 'created_asc',
    'updated_at': 'updated',
    'updated_at_asc': 'updated_asc',
    'filesize': 'filesize',
    'filesize_asc': 'filesize_asc',
    'score': 'score',
    'score_asc': 'score_asc',
    'favcount': 'favcount',
    'favcount_asc': 'favcount_asc',
  };
  final List<String> out = [];
  for (final String token in tags.trim().split(RegExp(r'\s+'))) {
    if (token.isEmpty) continue;
    final String lower = token.toLowerCase();
    if (lower.startsWith('favoritedby:')) {
      out.add('fav:${token.substring(token.indexOf(':') + 1)}');
      continue;
    }
    if (lower.startsWith('user:') || lower.startsWith('uploader:')) {
      out.add('artist:${token.substring(token.indexOf(':') + 1)}');
      continue;
    }
    if (lower.startsWith('order:')) {
      final String name = lower.substring('order:'.length);
      final String? mapped = orders[name];
      if (mapped != null) out.add('order:$mapped');
      continue;
    }
    if (lower.startsWith('rating:')) {
      final String value = lower.substring('rating:'.length);
      const Map<String, String> ratings = {
        'safe': 's',
        'questionable': 'q',
        'explicit': 'e',
        'unrated': 'u',
      };
      out.add('rating:${ratings[value] ?? value}');
      continue;
    }
    out.add(token);
  }
  return out.join(' ');
}

Rating _rating(Object? value) => switch ('$value'.toLowerCase()) {
  'safe' || 's' => Rating.s,
  'questionable' || 'q' => Rating.q,
  // Explicit and unrated both stay behind the NSFW gate:
  // unrated is never assumed safe.
  _ => Rating.e,
};

/// One API post (`/posts` item or `/posts/{id}`) as an app
/// [Post]: file/thumbnail URLs, dimensions, tags by
/// category (artist/character/species/general/…), score,
/// favorites, parent/children and the canonical post URL
/// as its source. Unavailable files keep the thumbnail so
/// the grid still paints, with the detail saying so.
Post yerfVclPostFromJson(Map<String, dynamic> json) {
  final Map<String, dynamic> file =
      (json['file'] as Map?)?.cast<String, dynamic>() ?? const {};
  final Map<String, dynamic> urls =
      (file['urls'] as Map?)?.cast<String, dynamic>() ?? const {};
  final bool available = file['available'] != false;
  final String? fileUrl = available ? urls['file'] as String? : null;
  final String? thumb = urls['thumbnail'] as String?;
  final Map<String, List<String>> tags = {};
  final Object? rawTags = json['tags'];
  if (rawTags is Map) {
    for (final MapEntry entry in rawTags.entries) {
      final List<String> names = [
        for (final Object? name in (entry.value as List? ?? const [])) '$name',
      ];
      if (names.isNotEmpty) tags['${entry.key}'] = names;
    }
  }
  final int id = (json['id'] as num?)?.toInt() ?? 0;
  final String url = '${json['url'] ?? '$yerfVclBaseUrl/post/$id'}';
  final List<int> children = [
    for (final Object? child in (json['children'] as List? ?? const []))
      if (child is num) child.toInt(),
  ];
  return Post(
    id: id,
    file: fileUrl ?? thumb,
    sample: fileUrl ?? thumb,
    preview: thumb ?? fileUrl,
    width: (file['width'] as num?)?.toInt() ?? 0,
    height: (file['height'] as num?)?.toInt() ?? 0,
    ext: '${file['ext'] ?? ''}',
    size: (file['size'] as num?)?.toInt() ?? 0,
    variants: null,
    tags: tags,
    uploaderId: 0,
    uploaderName: json['uploader'] as String?,
    createdAt:
        DateTime.tryParse('${json['created_at'] ?? ''}') ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    updatedAt: DateTime.tryParse('${json['updated_at'] ?? ''}'),
    score: (json['score'] as num?)?.toInt() ?? 0,
    vote: null,
    isDeleted: false,
    rating: _rating(json['rating']),
    favCount: (json['favorites'] as num?)?.toInt() ?? 0,
    isFavorited: false,
    commentCount: 0,
    description: '${json['description'] ?? ''}',
    sources: [url],
    pools: [
      for (final Object? pool in (json['pools'] as List? ?? const []))
        if (pool is Map && pool['id'] is num)
          (pool['id'] as num).toInt()
        else if (pool is num)
          pool.toInt(),
    ],
    relationships: Relationships(
      parentId: (json['parent_id'] as num?)?.toInt(),
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty ? true : null,
      children: children,
    ),
  );
}

/// Posts from a `/posts` search answer (`items` +
/// `next_cursor`/`next_page`); an answer without items is
/// an honest empty page, not an error.
List<Post> yerfVclPostsFromJson(Object? data) {
  if (data is! Map) return const [];
  final Object? items = data['items'];
  if (items is! List) return const [];
  return [
    for (final Object? item in items)
      if (item is Map) yerfVclPostFromJson(item.cast<String, dynamic>()),
  ];
}
