import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/post.dart';
import 'package:e1547/post/data/prohibited_content.dart';
import 'package:e1547/shared/shared.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// Rule34 (Kurosearch) post adapter (§210, §687):
/// Kurosearch only — tag browsing over the official
/// rule34.xxx dapi JSON with the user's own api_key/user_id,
/// favourites kept locally like kurosearch.com/favourites,
/// and Kurosearch's advanced-search select (sort
/// Date/Score/Updated + score filter + tag modifiers).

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
  // §688 HAR: posts carry tag_info [{tag,type,count}]
  // with type tag/artist/character/copyright/metadata.
  final Map<String, List<String>> categorized = {};
  final Object? tagInfo = json['tag_info'];
  if (tagInfo is List) {
    for (final Object? row in tagInfo) {
      if (row is! Map) continue;
      final String? name = _string(row['tag']);
      if (name == null) continue;
      final String category = switch ('${row['type']}'.toLowerCase()) {
        'artist' => 'artist',
        'character' => 'character',
        'copyright' => 'copyright',
        'metadata' => 'meta',
        _ => 'general',
      };
      (categorized[category] ??= []).add(name);
    }
  }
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
    tags: categorized.isEmpty ? {'general': tags} : categorized,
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
        // §688 HAR: Kurosearch asks fields=tag_info.
        'fields': 'tag_info',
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

/// §687 Kurosearch advanced-search select/filters,
/// translated from the app's advanced search tags:
/// sort select Date (default) / Score / Updated / Random,
/// score filter (`score:>=N`), rating select, upload-date
/// select (local), content type (local), and Kurosearch
/// tag modifiers: `+tag` include, `-tag` exclude,
/// `~tag` optional (two or more become an OR group).
class Rule34SearchSelect {
  const Rule34SearchSelect({
    required this.apiTags,
    this.rating,
    this.contentType,
    this.date,
  });

  final List<String> apiTags;
  final String? rating;
  final String? contentType;
  final String? date;
}

Rule34SearchSelect rule34SearchSelect(String tags) {
  String? contentType;
  String? rating;
  String? date;
  final List<String> apiTags = [];
  final List<String> optional = [];
  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    final String lower = raw.toLowerCase();
    if (lower.startsWith('type:')) {
      contentType = lower.substring(5);
      // §688 HAR kurosearch-play-video: video type is the
      // `video` tag itself in the API search.
      if (contentType == 'video') apiTags.add('video');
    } else if (lower.startsWith('rating:')) {
      rating = lower.substring(7);
      // Rating select goes to the API so pagination stays
      // full; local check in the client is the backstop.
      final String apiRating = switch (rating) {
        's' || 'safe' => 'safe',
        'q' || 'questionable' => 'questionable',
        'e' || 'explicit' => 'explicit',
        _ => '',
      };
      if (apiRating.isNotEmpty) apiTags.add('rating:$apiRating');
    } else if (lower.startsWith('date:')) {
      date = lower.substring(5);
    } else if (lower == 'order:score' ||
        lower == 'order:favs' ||
        lower == 'order:favcount' ||
        lower == 'sort:score') {
      apiTags.add('sort:score:desc');
    } else if (lower == 'order:updated' || lower == 'sort:updated') {
      apiTags.add('sort:updated:desc');
    } else if (lower == 'order:random' || lower == 'sort:random') {
      apiTags.add('sort:random:desc');
    } else if (lower.startsWith('order:') || lower.startsWith('sort:')) {
      // Date/New/id is the API default order.
      continue;
    } else if (lower == 'ai:only' || lower == 'ai:yes') {
      // §688 HAR kurosearch-ai: AI filter is the tag.
      apiTags.add('ai_generated');
    } else if (lower == 'ai:none' ||
        lower == 'ai:no' ||
        lower == 'noai' ||
        lower == '-ai') {
      // §688 HAR kurosearch-no-ai.
      apiTags.add('-ai_generated');
    } else if (lower.startsWith('favcount:') ||
        lower.startsWith('inpool:') ||
        lower.startsWith('ischild:') ||
        lower.startsWith('isparent:') ||
        lower.startsWith('status:')) {
      // Advanced filters with no Kurosearch/API equivalent:
      // dropped, never faked.
      continue;
    } else if (raw.startsWith('~') && raw.length > 1) {
      optional.add(raw.substring(1));
    } else if (raw.startsWith('+') && raw.length > 1) {
      apiTags.add(raw.substring(1));
    } else {
      // Plain include, -exclude, score:>=N filter, fav:<id>,
      // id:, parent:, user: pass to the API as Kurosearch does.
      apiTags.add(raw);
    }
  }
  if (optional.length == 1) {
    apiTags.add(optional.single);
  } else if (optional.length > 1) {
    apiTags.add('( ${optional.join(' ~ ')} )');
  }
  return Rule34SearchSelect(
    apiTags: apiTags,
    rating: rating,
    contentType: contentType,
    date: date,
  );
}

/// §1260: merged Kurosearch favourites page plan. Local
/// app favourites (new likes) come first, then the
/// account list fav:<id> through the API (old likes).
/// Returns the local slice for this page plus where to
/// start reading the account list to fill the page.
({List<int> localSlice, int apiStart, int fill}) kurosearchFavouritePagePlan(
  List<int> localIds, {
  required int page,
  required int perPage,
}) {
  final int offset = (page - 1) * perPage;
  final List<int> localSlice =
      localIds.skip(offset).take(perPage).toList();
  final int fill = perPage - localSlice.length;
  int apiStart = offset + localSlice.length - localIds.length;
  if (apiStart < 0) apiStart = 0;
  return (localSlice: localSlice, apiStart: apiStart, fill: fill);
}

/// §687 local Kurosearch favourites (kurosearch.com/
/// favourites has no dedicated account: favourites live
/// locally, Drive backup optional on the site). Stored
/// per user_id on this device only; newest first.
class KurosearchFavourites {
  KurosearchFavourites._();

  static final KurosearchFavourites instance = KurosearchFavourites._();

  static String _key(String? userId) =>
      'kurosearchFavourites.v1.${userId ?? 'local'}';

  final Map<String, List<int>> _cache = {};

  Future<List<int>> ids(String? userId) async {
    final List<int>? cached = _cache[_key(userId)];
    if (cached != null) return List.of(cached);
    List<int> loaded = [];
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_key(userId));
      if (raw != null && raw.isNotEmpty) {
        loaded = [
          for (final Object? value in jsonDecode(raw) as List)
            if (value is int) value,
        ];
      }
    } on Object {
      loaded = [];
    }
    _cache[_key(userId)] = loaded;
    return List.of(loaded);
  }

  Future<bool> contains(String? userId, int postId) async =>
      (await ids(userId)).contains(postId);

  Future<void> setFavourite(
    String? userId,
    int postId, {
    required bool favourite,
  }) async {
    final List<int> current = await ids(userId);
    current.remove(postId);
    if (favourite) current.insert(0, postId);
    _cache[_key(userId)] = current;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(userId), jsonEncode(current));
    } on Object {
      // In-memory state still applies this run.
    }
  }

  /// §1284: merge ids read from the site's own
  /// favourites store into the app list (newest app
  /// likes first, then site ids not already held),
  /// persisted like [setFavourite]. Returns merged.
  Future<List<int>> mergeSiteIds(
    String? userId,
    List<int> siteIds,
  ) async {
    final List<int> current = await ids(userId);
    final Set<int> seen = current.toSet();
    for (final int id in siteIds) {
      if (id > 0 && seen.add(id)) current.add(id);
    }
    _cache[_key(userId)] = current;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(userId), jsonEncode(current));
    } on Object {
      // In-memory state still applies this run.
    }
    return List.of(current);
  }
}

/// §1284 (Okami 2026-12-31 10:25 CST: «En kurosearch
/// aun no se sincronizan los favourites, recuerda que
/// son esos», kurosearch.com/favourites): Kurosearch
/// has no dedicated account — its favourites live in
/// the browser profile's IndexedDB `kurosearch` store
/// `favourite_posts` (prior HAR home chunks:
/// getAll/put/delete on that store, Drive backup
/// manual on /account), NOT on the rule34.xxx account
/// list §1260 read as fav:<id>. Okami's HAR
/// 2026-12-31 10:27 CST (kurosearch-favourites-
/// 5b72e158.har, sanitized) confirms it: opening
/// /favourites fires no account/API request at all —
/// only SPA assets plus media — and the page chunk
/// renders the local store's posts/ids directly, so
/// there is no server list to sync from. Honest
/// limit: this reads the app web-session profile's
/// store; favourites held only in an external
/// browser profile reach it only via the site's own
/// backup/restore into that profile. This script runs
/// in the seeded hidden web session standing on
/// /favourites and answers the stored ids, newest
/// (indexedAt) first; no values beyond ids leave.
const String kurosearchFavouritesSyncScript = r'''
(function(){
  var done = false;
  var finish = function(outcome, ids){
    if (done) return; done = true;
    post(JSON.stringify({outcome: outcome, ids: ids || []}));
  };
  setTimeout(function(){ finish('timeout', []); }, 15000);
  try {
    var open = indexedDB.open('kurosearch');
    open.onerror = function(){ finish('error', []); };
    open.onsuccess = function(){
      var db = open.result;
      try {
        if (!db.objectStoreNames.contains('favourite_posts')) {
          finish('no-store', []); return;
        }
        var req = db.transaction('favourite_posts', 'readonly')
          .objectStore('favourite_posts').getAll();
        req.onerror = function(){ finish('error', []); };
        req.onsuccess = function(){
          var rows = (req.result || []).filter(function(r){
            return r && Number(r.id) > 0;
          });
          rows.sort(function(a, b){
            var ta = a.indexedAt ? new Date(a.indexedAt).getTime() : 0;
            var tb = b.indexedAt ? new Date(b.indexedAt).getTime() : 0;
            return tb - ta;
          });
          finish(rows.length ? 'ok' : 'empty',
            rows.map(function(r){ return Number(r.id); }));
        };
      } catch (e) { finish('error', []); }
    };
  } catch (e) { finish('error', []); }
})();
''';

/// §1284: ids from a [kurosearchFavouritesSyncScript]
/// answer; anything malformed is no sync, never a
/// guessed list.
({String outcome, List<int> ids}) kurosearchFavouritesSyncParse(
  Object? decoded,
) {
  if (decoded is! Map) return (outcome: 'error', ids: const []);
  final Object? raw = decoded['ids'];
  final List<int> ids = [];
  final Set<int> seen = {};
  if (raw is List) {
    for (final Object? value in raw) {
      final int id = value is int
          ? value
          : int.tryParse('${value ?? ''}') ?? 0;
      if (id > 0 && seen.add(id)) ids.add(id);
    }
  }
  return (outcome: '${decoded['outcome'] ?? 'error'}', ids: ids);
}
