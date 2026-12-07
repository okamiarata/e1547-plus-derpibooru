import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';

/// Bluesky post/profile mapping (AT Protocol AppView JSON).
///
/// One Post per Bluesky post, one image per Post (the app model):
/// a multi-image post shows its first image; a video embed maps
/// to its HLS playlist (`m3u8`, played by MediaKit/mpv); a
/// text-only or quote-only post has no file, so the grid shows
/// the unavailable icon and the detail page shows the text — the
/// Twitter pattern. Hashtags (rich-text facets + record tags)
/// become general tags, the author handle is the uploader, likes
/// are score/favCount, replies are commentCount. Repost count has
/// no Post field and is not shown. The rating comes from content
/// labels and is approximate (see `blueskyRatingFromLabels`).
class BlueskyPostView {
  const BlueskyPostView({
    required this.post,
    required this.uri,
    required this.cid,
    this.likeUri,
    this.repostUri,
    this.authorDisplayName,
    this.authorAvatarUrl,
  });

  final Post post;
  final String uri;
  final String cid;

  /// The viewer's like record URI, when signed in and liked.
  final String? likeUri;

  /// The viewer's repost record URI, when present.
  final String? repostUri;

  /// Author display name / avatar, for the comments view (the
  /// Post itself only carries the handle).
  final String? authorDisplayName;
  final String? authorAvatarUrl;
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const {};
}

List<Object?> _list(Object? value) =>
    value is List ? value.cast<Object?>() : const [];

String? _string(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

int _int(Object? value) => value is num ? value.round() : 0;

DateTime _date(Object? value) =>
    DateTime.tryParse(value?.toString() ?? '') ??
    DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

({int width, int height}) _aspect(Object? value) {
  final Map<String, dynamic> aspect = _map(value);
  final int width = _int(aspect['width']);
  final int height = _int(aspect['height']);
  return (width: width > 0 ? width : 1000, height: height > 0 ? height : 1000);
}

String _extensionOf(String url, String fallback) {
  final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot < 0) return fallback;
  final String ext = path.substring(dot + 1);
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : fallback;
}

/// Hashtags of a post record: rich-text facet tags plus the
/// record's own `tags`, lowercased and deduped. Facet tags keep
/// their spelling minus the `#`; spaces become underscores so the
/// tag input/search form round-trips.
List<String> blueskyHashtags(Map<String, dynamic> record) {
  final List<String> tags = [];
  final Set<String> seen = {};
  void add(Object? raw) {
    String? tag = _string(raw);
    if (tag == null) return;
    if (tag.startsWith('#')) tag = tag.substring(1);
    tag = tag.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_');
    if (tag.isNotEmpty && seen.add(tag)) tags.add(tag);
  }

  for (final Object? facetValue in _list(record['facets'])) {
    final Map<String, dynamic> facet = _map(facetValue);
    for (final Object? featureValue in _list(facet['features'])) {
      final Map<String, dynamic> feature = _map(featureValue);
      if (feature[r'$type'] == 'app.bsky.richtext.facet#tag') {
        add(feature['tag']);
      }
    }
  }
  for (final Object? tag in _list(record['tags'])) {
    add(tag);
  }
  return tags;
}

/// Maps one AppView post view (`app.bsky.feed.defs#postView`) to
/// a Post, registering its ref for detail/like lookups. Returns
/// `null` for a malformed view without URI/CID/author.
BlueskyPostView? blueskyPostFromView(Object? value) {
  final Map<String, dynamic> view = _map(value);
  final String? uri = _string(view['uri']);
  final String? cid = _string(view['cid']);
  final Map<String, dynamic> author = _map(view['author']);
  final String? handle = _string(author['handle']);
  final String? did = _string(author['did']);
  if (uri == null || cid == null || handle == null || did == null) {
    return null;
  }
  final Map<String, dynamic> record = _map(view['record']);
  final String text = _string(record['text']) ?? '';
  final String rkey = uri.split('/').last;

  String? file;
  String? sample;
  String? preview;
  // Text-only until a real media embed proves otherwise: no
  // fake 1000x1000 jpg placeholder for a post with no image.
  String ext = 'txt';
  int width = 0;
  int height = 0;

  void applyImages(Map<String, dynamic> embed) {
    final List<Object?> images = _list(embed['images']);
    if (images.isEmpty) return;
    final Map<String, dynamic> first = _map(images.first);
    file = _string(first['fullsize']);
    sample = file;
    preview = _string(first['thumb']) ?? file;
    if (file != null) ext = _extensionOf(file!, 'jpg');
    final ({int width, int height}) aspect = _aspect(first['aspectRatio']);
    width = aspect.width;
    height = aspect.height;
  }

  void applyVideo(Map<String, dynamic> embed) {
    file = _string(embed['playlist']);
    preview = _string(embed['thumbnail']);
    sample = preview;
    ext = 'm3u8';
    final ({int width, int height}) aspect = _aspect(embed['aspectRatio']);
    width = aspect.width;
    height = aspect.height;
  }

  void applyExternal(Map<String, dynamic> embed) {
    final Map<String, dynamic> external = _map(embed['external']);
    final String? thumb = _string(external['thumb']);
    if (thumb == null) return;
    file = thumb;
    sample = thumb;
    preview = thumb;
    ext = _extensionOf(thumb, 'jpg');
    width = 1000;
    height = 1000;
  }

  void applyEmbed(Object? embedValue) {
    final Map<String, dynamic> embed = _map(embedValue);
    switch (embed[r'$type']) {
      case 'app.bsky.embed.images#view':
        applyImages(embed);
      case 'app.bsky.embed.video#view':
        applyVideo(embed);
      case 'app.bsky.embed.external#view':
        applyExternal(embed);
      case 'app.bsky.embed.recordWithMedia#view':
        applyEmbed(embed['media']);
      default:
        // Quote-only embeds and unknown kinds: text post.
        break;
    }
  }

  applyEmbed(view['embed']);

  final List<Object?> labels = [
    ..._list(view['labels']),
    ..._list(_map(record['labels'])['values']),
  ];
  final Map<String, dynamic> viewer = _map(view['viewer']);
  final String? likeUri = _string(viewer['like']);
  final String? repostUri = _string(viewer['repost']);
  final int likeCount = _int(view['likeCount']);

  final int id = registerBlueskyPostRef(
    BlueskyPostRef(uri: uri, cid: cid, handle: handle, rkey: rkey),
  );
  final Post post = Post(
    id: id,
    file: file,
    sample: sample,
    preview: preview,
    width: width,
    height: height,
    ext: ext,
    size: 0,
    variants: file != null && ext == 'm3u8' ? {'${width}x$height': file} : null,
    tags: {'general': blueskyHashtags(record)},
    uploaderId: blueskyUserId(did),
    uploaderName: handle,
    createdAt: _date(record['createdAt'] ?? view['indexedAt']),
    updatedAt: null,
    score: likeCount,
    vote: null,
    isDeleted: false,
    rating: Rating.values.byName(blueskyRatingFromLabels(labels)),
    favCount: likeCount,
    isFavorited: likeUri != null,
    commentCount: _int(view['replyCount']),
    description: text,
    sources: [blueskyPostUrl(handle, rkey)],
    pools: null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );
  return BlueskyPostView(
    post: post,
    uri: uri,
    cid: cid,
    likeUri: likeUri,
    repostUri: repostUri,
    authorDisplayName: _string(author['displayName']),
    authorAvatarUrl: _string(author['avatar']),
  );
}

/// Maps a feed page (`{feed: [{post: …}], cursor}`) to posts,
/// skipping malformed/blocked entries. Reposts map to the
/// original post; the caller's dedupe drops repeats.
List<BlueskyPostView> blueskyPostsFromFeed(Map<String, dynamic> json) {
  final List<BlueskyPostView> result = [];
  for (final Object? item in _list(json['feed'])) {
    final BlueskyPostView? parsed = blueskyPostFromView(_map(item)['post']);
    if (parsed != null) result.add(parsed);
  }
  return result;
}

/// Maps a search page (`{posts: […], cursor}`) to posts.
List<BlueskyPostView> blueskyPostsFromSearch(Map<String, dynamic> json) {
  final List<BlueskyPostView> result = [];
  for (final Object? item in _list(json['posts'])) {
    final BlueskyPostView? parsed = blueskyPostFromView(item);
    if (parsed != null) result.add(parsed);
  }
  return result;
}

/// Flattens a thread view (`app.bsky.feed.getPostThread`):
/// parents first (oldest ancestor first), then the post, then
/// replies depth-first. Blocked/not-found nodes are skipped.
List<BlueskyPostView> blueskyThreadFromJson(Map<String, dynamic> json) {
  final List<BlueskyPostView> result = [];
  final Set<int> seen = {};

  void add(Object? postValue) {
    final BlueskyPostView? parsed = blueskyPostFromView(postValue);
    if (parsed != null && seen.add(parsed.post.id)) result.add(parsed);
  }

  void addParents(Map<String, dynamic> node) {
    final Object? parent = node['parent'];
    if (parent is Map) {
      final Map<String, dynamic> parentNode = _map(parent);
      addParents(parentNode);
      add(parentNode['post']);
    }
  }

  void addReplies(Map<String, dynamic> node) {
    for (final Object? reply in _list(node['replies'])) {
      final Map<String, dynamic> replyNode = _map(reply);
      add(replyNode['post']);
      addReplies(replyNode);
    }
  }

  final Map<String, dynamic> thread = _map(json['thread']);
  if (thread.isEmpty) return result;
  addParents(thread);
  add(thread['post']);
  addReplies(thread);
  return result;
}

/// Flattens a thread view into comment entries for the
/// comments view: parents first, then the original post, then
/// replies depth-first with their nesting depth. Text-only
/// replies carry no media post, so they render as text only.
List<ThreadCommentEntry> blueskyThreadCommentsFromJson(
  Map<String, dynamic> json,
) {
  final List<ThreadCommentEntry> result = [];
  final Set<int> seen = {};

  void add(Object? postValue, {int depth = 0, bool isOriginal = false}) {
    final BlueskyPostView? parsed = blueskyPostFromView(postValue);
    if (parsed == null || !seen.add(parsed.post.id)) return;
    result.add(
      threadCommentFromPost(
        parsed.post,
        authorName: parsed.authorDisplayName ?? parsed.post.uploaderName,
        authorHandle: parsed.authorDisplayName == null
            ? null
            : parsed.post.uploaderName,
        authorAvatarUrl: parsed.authorAvatarUrl,
        depth: depth,
        isOriginal: isOriginal,
      ),
    );
  }

  void addParents(Map<String, dynamic> node) {
    final Object? parent = node['parent'];
    if (parent is Map) {
      final Map<String, dynamic> parentNode = _map(parent);
      addParents(parentNode);
      add(parentNode['post']);
    }
  }

  void addReplies(Map<String, dynamic> node, int depth) {
    for (final Object? reply in _list(node['replies'])) {
      final Map<String, dynamic> replyNode = _map(reply);
      add(replyNode['post'], depth: depth);
      addReplies(replyNode, depth + 1);
    }
  }

  final Map<String, dynamic> thread = _map(json['thread']);
  if (thread.isEmpty) return result;
  addParents(thread);
  add(thread['post'], isOriginal: true);
  addReplies(thread, 1);
  return result;
}

/// Maps a profile view (`app.bsky.actor.getProfile`) to a User.
/// The display name rides in `levelString` (the profile page's
/// subtitle slot), the handle is the name uploads search by.
User? blueskyUserFromProfile(Map<String, dynamic> json) {
  final String? did = _string(json['did']);
  final String? handle = _string(json['handle']);
  if (did == null || handle == null) return null;
  return User(
    id: blueskyUserId(did),
    name: handle,
    avatarId: null,
    avatarUrl: _string(json['avatar']),
    about: UserAbout(bio: _string(json['description']), comission: null),
    stats: UserStats(
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
      levelString: _string(json['displayName']),
      favoriteCount: null,
      postUpdateCount: null,
      postUploadCount: json['postsCount'] is num
          ? _int(json['postsCount'])
          : null,
      forumPostCount: json['followersCount'] is num
          ? _int(json['followersCount'])
          : null,
      commentCount: json['followsCount'] is num
          ? _int(json['followsCount'])
          : null,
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

/// Maps one actor search result to a PartialUser.
PartialUser? blueskyPartialUserFromActor(Object? value) {
  final Map<String, dynamic> actor = _map(value);
  final String? did = _string(actor['did']);
  final String? handle = _string(actor['handle']);
  if (did == null || handle == null) return null;
  return PartialUser(
    id: blueskyUserId(did),
    name: handle,
    avatarId: null,
    avatarUrl: _string(actor['avatar']),
  );
}

/// Fetches the post a bsky.app link points at, as guest (the
/// shared References/tag-sync path: the link's source may differ
/// from the active one, and public reads need no session).
/// Returns `null` when the link is not a Bluesky post link.
Future<BlueskyPostView?> fetchBlueskyPostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
}) async {
  final BlueskyLink? parsed = parseBlueskyLink(link);
  if (parsed == null ||
      parsed.kind != 'post' ||
      parsed.handle == null ||
      parsed.rkey == null) {
    return null;
  }
  final BlueskyApiClient api = BlueskyApiClient(dio: dio);
  final String handle = parsed.handle!;
  final String did;
  if (handle.startsWith('did:')) {
    did = handle;
  } else {
    final Map<String, dynamic> profile = await api.get(
      'app.bsky.actor.getProfile',
      queryParameters: {'actor': handle},
      cancelToken: cancelToken,
    );
    final Object? resolved = profile['did'];
    if (resolved is! String || resolved.isEmpty) return null;
    did = resolved;
  }
  final String uri = 'at://$did/app.bsky.feed.post/${parsed.rkey}';
  final Map<String, dynamic> json = await api.get(
    'app.bsky.feed.getPosts',
    queryParameters: {
      'uris': [uri],
    },
    cancelToken: cancelToken,
  );
  final List<BlueskyPostView> views = blueskyPostsFromSearch(json);
  return views.isEmpty ? null : views.first;
}
