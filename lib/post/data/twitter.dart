/// Twitter / X post and page parsing.
///
/// Three read paths (see TWITTER.md for the design and the live
/// verification):
///
/// - **FxTwitter v2** (`https://api.fxtwitter.com`, no auth) for
///   profiles, single tweets, threads and trends. The JSON shapes
///   below were checked against real captured responses (fixtures
///   in `test/post/data/fixtures/twitter/`, fetched live 2026-12-03)
///   and the spec at `https://api.fxtwitter.com/2/openapi.json`.
/// - **Nitter HTML** for search (`GET {instance}/search?f=tweets&q=...`).
///   The selectors mirror the instance's own markup
///   (`src/views/tweet.nim` in the archived zedeus/nitter, and
///   `src/views/timeline.nim` for the `cursor` "Load more" link).
///   Nitter serves its media through relative `/pic/…` and `/vid/…`
///   proxy URLs, so the parser resolves them against the instance
///   it searched (round 24 fix — see TWITTER.md). The search
///   fixtures are hand-built from that markup, plus one real page
///   captured live from `https://nohup.cz` (the default instance)
///   in `test/post/data/fixtures/twitter/search-nohup-real.html`.
/// - **Nitter HTML** for Twitter lists (`GET
///   {instance}/search?f=lists&q=...` for the list search, `GET
///   {instance}/i/lists/{id}` for a list's timeline — round 24,
///   see TWITTER.md). A list's timeline is a standard Nitter
///   timeline, so its items are parsed with
///   [twitterSearchPageFromHtml]; only the list search has its own
///   parser ([twitterListsFromHtml]).
///
/// Everything here is defensive: FxTwitter is a third-party proxy
/// that can break or change shape without notice, and a Nitter
/// instance can answer a bot-challenge page instead of results. A
/// search item that fails to parse is skipped (the grid shows the
/// rest); a single tweet that fails to parse throws a
/// [FormatException] with a readable message.

library;

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;
import 'package:intl/intl.dart';

final _logger = Logger('Twitter');

/// One trend from FxTwitter's `/2/trends` (`name` + `context`, e.g.
/// "Gaming · Trending"). Tapping one runs a Nitter search for it.
class TwitterTrend {
  const TwitterTrend({required this.name, this.context});

  final String name;
  final String? context;
}

/// Parses FxTwitter's `/2/trends` response into trends.
List<TwitterTrend> twitterTrendsFromJson(Map<String, dynamic> json) {
  final List<dynamic> trends = json['trends'] as List? ?? const [];
  return trends
      .whereType<Map<String, dynamic>>()
      .map(
        (trend) => TwitterTrend(
          name: trend['name']?.toString() ?? '',
          context: trend['context']?.toString(),
        ),
      )
      .where((trend) => trend.name.isNotEmpty)
      .toList();
}

/// A parsed FxTwitter status (`/2/status/{id}`) as an e1547 post.
///
/// - `id` is the status id (a 64-bit snowflake, parsed from the
///   JSON string — it fits in a Dart int).
/// - `file`/`sample`/`preview` come from the first media item:
///   a photo's `?name=orig` URL is the file, `?name=medium` the
///   sample and `?name=small` the preview; a video's direct mp4
///   URL is the file and its `thumbnail_url` the preview. A
///   text-only tweet has no file at all (the grid shows the
///   unavailable icon and the detail page shows the text — see
///   TWITTER.md).
/// - `score`/`favCount` are the like count; `commentCount` the
///   reply count. There is no vote and no fav state: the source is
///   read-only and guest-only.
/// - `rating` is `q` when `possibly_sensitive` is true, else `s`.
/// - `tags` are the `#hashtags` of the text, all `general`.
/// - `sources` holds the canonical x.com status URL.
Post twitterPostFromStatus(Map<String, dynamic> json) {
  final int? id = int.tryParse(json['id']?.toString() ?? '');
  if (id == null) {
    throw const FormatException('Twitter: status has no numeric id.');
  }
  final Map<String, dynamic> author =
      json['author'] as Map<String, dynamic>? ?? const {};
  final String screenName = author['screen_name']?.toString() ?? '';
  final String text = json['text']?.toString() ?? '';
  final String url =
      json['url']?.toString() ??
      (screenName.isEmpty
          ? 'https://x.com/i/status/$id'
          : twitterStatusUrl(screenName, id));

  String? file;
  String? sample;
  String? preview;
  String ext = 'jpg';
  int width = 400;
  int height = 400;
  Map<String, String?>? variants;
  final Map<String, dynamic> media =
      json['media'] as Map<String, dynamic>? ?? const {};
  final List<Map<String, dynamic>> videos = (media['videos'] as List? ?? [])
      .whereType<Map<String, dynamic>>()
      .toList();
  final List<Map<String, dynamic>> photos = (media['photos'] as List? ?? [])
      .whereType<Map<String, dynamic>>()
      .toList();
  if (videos.isNotEmpty) {
    final Map<String, dynamic> video = videos.first;
    final String? videoUrl = video['url']?.toString();
    if (videoUrl != null && videoUrl.isNotEmpty) {
      file = videoUrl;
      ext = 'mp4';
      width = _intOf(video['width']) ?? 400;
      height = _intOf(video['height']) ?? 400;
      preview = video['thumbnail_url']?.toString();
      variants = {'${width}x$height': file};
    }
  } else if (photos.isNotEmpty) {
    final Map<String, dynamic> photo = photos.first;
    final String? photoUrl = photo['url']?.toString();
    if (photoUrl != null && photoUrl.isNotEmpty) {
      // GIFs arrive as photos with a `transcode_url` (mp4): the
      // file is the video, the still is the preview.
      final String? transcode = photo['transcode_url']?.toString();
      if (photo['type'] == 'gif' && transcode != null && transcode.isNotEmpty) {
        file = transcode;
        ext = 'mp4';
        preview = twitterPreviewVariantUrl(photoUrl, 'small');
      } else {
        file = photoUrl;
        ext = _twitterMediaExtension(photoUrl);
        sample = twitterPreviewVariantUrl(photoUrl, 'medium');
        preview = twitterPreviewVariantUrl(photoUrl, 'small');
      }
      width = _intOf(photo['width']) ?? 400;
      height = _intOf(photo['height']) ?? 400;
    }
  }
  preview ??= file;

  final int likes = _intOf(json['likes']) ?? 0;
  final List<String> hashtags = _hashtagsOf(text);
  return Post(
    id: id,
    file: file,
    sample: sample,
    preview: preview,
    width: width,
    height: height,
    ext: ext,
    size: 0,
    variants: variants,
    tags: {'general': hashtags},
    uploaderId: int.tryParse(author['id']?.toString() ?? '') ?? 0,
    uploaderName: screenName.isEmpty ? null : screenName,
    createdAt: _twitterCreatedAt(json),
    updatedAt: null,
    score: likes,
    vote: null,
    isDeleted: false,
    rating: json['possibly_sensitive'] == true ? Rating.q : Rating.s,
    favCount: likes,
    isFavorited: false,
    commentCount: _intOf(json['replies']) ?? 0,
    description: text,
    sources: [url],
    pools: const [],
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );
}

/// Parses FxTwitter's `/2/thread/{id}` response into the thread's
/// tweets (the list includes the status itself).
List<Post> twitterThreadFromJson(Map<String, dynamic> json) {
  final List<dynamic> thread = json['thread'] as List? ?? const [];
  return thread
      .whereType<Map<String, dynamic>>()
      .map((item) {
        try {
          return twitterPostFromStatus(item);
        } on Object catch (e) {
          _logger.debug('Skipping unparseable thread tweet', {'error': e});
          return null;
        }
      })
      .whereType<Post>()
      .toList();
}

/// Parses FxTwitter's `/2/thread/{id}` response into comment
/// entries for the comments view (the same pattern as Bluesky
/// replies): text-only tweets carry no media post, so they
/// render as text only, never as an empty image tile.
List<ThreadCommentEntry> twitterThreadCommentsFromJson(
  Map<String, dynamic> json, {
  int? originalId,
}) {
  final List<dynamic> thread = json['thread'] as List? ?? const [];
  final List<ThreadCommentEntry> result = [];
  final Set<int> seen = {};
  for (final Map<String, dynamic> item
      in thread.whereType<Map<String, dynamic>>()) {
    try {
      final Post post = twitterPostFromStatus(item);
      if (!seen.add(post.id)) continue;
      final Map<String, dynamic> author =
          item['author'] as Map<String, dynamic>? ?? const {};
      final String? displayName = author['name']?.toString().trim();
      final String? avatar = author['avatar_url']?.toString().trim();
      result.add(
        threadCommentFromPost(
          post,
          authorName: displayName == null || displayName.isEmpty
              ? post.uploaderName
              : displayName,
          authorHandle: displayName == null || displayName.isEmpty
              ? null
              : post.uploaderName,
          authorAvatarUrl: avatar == null || avatar.isEmpty ? null : avatar,
          isOriginal: post.id == originalId,
        ),
      );
    } on Object catch (e) {
      _logger.debug('Skipping unparseable thread tweet', {'error': e});
    }
  }
  return result;
}

/// A parsed FxTwitter profile (`/2/profile/{handle}`) as an e1547
/// user.
///
/// X user ids are numeric, so the id is real here (unlike
/// FurAffinity's UUIDs) — but there is no `/2/user/{id}` endpoint,
/// so users are still only ever looked up by handle.
User twitterUserFromProfile(Map<String, dynamic> json) {
  final Map<String, dynamic> user =
      json['user'] as Map<String, dynamic>? ?? json;
  final String screenName = user['screen_name']?.toString() ?? '';
  final String? avatarUrl = user['avatar_url']?.toString();
  final String? bio = user['description']?.toString();
  final DateTime? joined = _twitterDate(user['joined']?.toString());
  return User(
    id: int.tryParse(user['id']?.toString() ?? '') ?? 0,
    name: screenName,
    avatarId: null,
    avatarUrl: avatarUrl?.isEmpty ?? true ? null : avatarUrl,
    about: UserAbout(bio: bio?.isEmpty ?? true ? null : bio, comission: null),
    stats: UserStats(
      createdAt: joined,
      levelString: user['name']?.toString(),
      favoriteCount: _intOf(user['likes']),
      postUpdateCount: null,
      postUploadCount: _intOf(user['statuses']),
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

/// The created date of an FxTwitter status: `created_timestamp`
/// (unix seconds) first, else the `created_at` Twitter date string
/// (`Wed Dec 02 21:23:10 +0000 2026`).
DateTime _twitterCreatedAt(Map<String, dynamic> json) {
  final int? seconds = _intOf(json['created_timestamp']);
  if (seconds != null && seconds > 0) {
    return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
  }
  return _twitterDate(json['created_at']?.toString()) ??
      DateTime.fromMillisecondsSinceEpoch(0);
}

/// Parses a Twitter date string (`Wed Dec 02 21:23:10 +0000 2026`),
/// or `null` when it cannot be parsed.
DateTime? _twitterDate(String? text) {
  if (text == null) return null;
  final String trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  try {
    return DateFormat('EEE MMM dd HH:mm:ss +0000 yyyy', 'en_US').parse(trimmed);
  } on FormatException {
    return null;
  }
}

/// Parses a Nitter date title (`Dec 2, 2026 · 9:23 PM UTC`, the
/// `title` of the `span.tweet-date a` — see `getTime` in
/// `src/formatters.nim`), or `null` when it cannot be parsed.
DateTime? _nitterDate(String? text) {
  if (text == null) return null;
  final String trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  try {
    return DateFormat("MMM d, yyyy · h:mm a 'UTC'", 'en_US').parse(trimmed);
  } on FormatException {
    return null;
  }
}

int? _intOf(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

final RegExp _hashtagRegExp = RegExp(r'#([A-Za-z0-9_]+)');

/// The `#hashtags` of [text], without the `#`, de-duplicated in
/// first-seen order.
List<String> _hashtagsOf(String text) {
  final List<String> tags = [];
  final Set<String> seen = {};
  for (final RegExpMatch match in _hashtagRegExp.allMatches(text)) {
    final String tag = match.group(1)!;
    if (seen.add(tag)) tags.add(tag);
  }
  return tags;
}

/// The file extension of a Twitter media URL (from the path before
/// any query string), or `'jpg'` when it cannot be told.
String _twitterMediaExtension(String url) {
  final String path = url.split('?').first.split('#').first;
  final int dot = path.lastIndexOf('.');
  final int slash = path.lastIndexOf('/');
  if (dot < 0 || dot < slash) return 'jpg';
  final String ext = path.substring(dot + 1).toLowerCase();
  if (ext.isEmpty || ext.length > 5 || !RegExp(r'^[a-z0-9]+$').hasMatch(ext)) {
    return 'jpg';
  }
  return ext;
}

/// Resolves a possibly-relative Nitter URL against the search
/// instance ([instance], e.g. `https://nohup.cz`). Nitter serves
/// its media through its own `/pic/…` (and `/vid/…`) proxy with
/// relative URLs, so a bare `/pic/orig/…` has no host for the image
/// loader — this is what made Nitter search images not load at
/// all (round 24 fix). Absolute URLs (direct `pbs.twimg.com` /
/// `video.twimg.com` links, which some instances serve instead)
/// pass through unchanged; with no usable instance the URL is
/// returned as-is.
String _nitterAbsoluteUrl(String url, String instance) {
  if (url.isEmpty) return url;
  final Uri? uri = Uri.tryParse(url);
  if (uri == null) return url;
  if (uri.hasScheme) return url;
  final Uri? base = Uri.tryParse(instance);
  if (base == null || !base.hasScheme || base.host.isEmpty) return url;
  return base.resolveUri(uri).toString();
}

/// The `small`/`medium` variant of a Nitter `/pic/orig/…` photo
/// URL: the proxy path without `orig/`, with the variant encoded
/// the way Nitter's own `<img>` does it —
///
/// `/pic/media%2FHYpcDPJXQAAgwgC.jpg%3Fname%3Dsmall%26format%3Dwebp`
///
/// (the `?name=small&format=webp` is percent-encoded *inside* the
/// last path segment, not a real query string). Returns `null`
/// when [absoluteUrl] is not a `/pic/orig/…` URL, so the caller
/// falls back to [twitterPreviewVariantUrl] (direct
/// `pbs.twimg.com` links).
String? _nitterPicVariantUrl(String absoluteUrl, String variant) {
  final Uri? uri = Uri.tryParse(absoluteUrl);
  if (uri == null || !uri.hasScheme) return null;
  // Use `path` (still percent-encoded), not `pathSegments` (which
  // decodes `%2F` and would split the media id into segments).
  const String prefix = '/pic/orig/';
  if (!uri.path.startsWith(prefix)) return null;
  final String rest = uri.path.substring(prefix.length);
  if (rest.isEmpty) return null;
  return '${uri.scheme}://${uri.authority}/pic/$rest'
      '%3Fname%3D$variant%26format%3Dwebp';
}

/// The `?name=<variant>` variant of a `pbs.twimg.com` media URL
/// (`thumb`, `small`, `medium`, `large`, `orig`, `900x900`).
/// Other hosts (e.g. `video.twimg.com` thumbnails) are returned
/// unchanged — their URLs carry no `name` parameter.
String twitterPreviewVariantUrl(String url, String variant) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.host != 'pbs.twimg.com') return url;
  final Map<String, String> params = Map.of(uri.queryParameters);
  params['name'] = variant;
  return uri.replace(queryParameters: params).toString();
}

/// Whether [html] looks like a Nitter timeline/search page rather
/// than an error, shield or unrelated page. Empty results still
/// carry the timeline footer/end markers; a page with none of the
/// markers is unparseable for failover purposes.
bool isNitterTimelineHtml(String html) =>
    html.contains('timeline-item') ||
    html.contains('timeline-footer') ||
    html.contains('timeline-end');

/// A parsed Nitter search page: the tweets on it, and the `cursor`
/// of the "Load more" link when the page has one (the next page is
/// fetched with the same `q` plus `cursor=<cursor>` — see
/// `renderMore` in `src/views/timeline.nim`; the value itself is
/// the GraphQL bottom cursor, or `maxid:<id>` when the search used
/// `until`).
///
/// [instance] is the base URL of the Nitter instance the page was
/// fetched from: Nitter serves media through relative `/pic/…` and
/// `/vid/…` proxy URLs, which are resolved against it (see
/// [_nitterAbsoluteUrl]).
({List<Post> posts, String? nextCursor}) twitterSearchPageFromHtml(
  String html,
  String instance,
) {
  if (!isNitterTimelineHtml(html)) {
    throw const FormatException('Nitter page has no timeline');
  }
  final Document doc = parse(html);
  final List<Post> posts = doc
      .querySelectorAll('div.timeline-item')
      .map((item) => twitterPostFromNitterItem(item, instance))
      .whereType<Post>()
      .toList();
  String? nextCursor;
  final Element? moreLink = doc.querySelector(
    'div.show-more a[href*="cursor="]',
  );
  final String? href = moreLink?.attributes['href'];
  if (href != null && href.isNotEmpty) {
    nextCursor = Uri.tryParse(href)?.queryParameters['cursor'];
    if (nextCursor != null && nextCursor.isEmpty) nextCursor = null;
  }
  return (posts: posts, nextCursor: nextCursor);
}

/// One parsed Nitter search item (`div.timeline-item`, see
/// `renderTweet` in `src/views/tweet.nim`), or `null` when the item
/// cannot be parsed (an unavailable tweet, or markup the parser
/// does not recognize — a malformed item must not break the grid).
///
/// [instance] is the base URL of the Nitter instance the page was
/// fetched from: media URLs in the markup are relative (`/pic/…`,
/// `/vid/…`) and are resolved against it.
///
/// The author avatar (`a.tweet-avatar img`, also a relative
/// `/pic/profile_images/…` URL) is intentionally not parsed: [Post]
/// carries no author-avatar field — the avatar shown on the detail
/// page and profile comes from the FxTwitter profile, whose
/// `avatar_url` is an absolute `pbs.twimg.com` URL.
Post? twitterPostFromNitterItem(Element item, String instance) {
  try {
    if (item.classes.contains('unavailable')) return null;
    final String username = item.attributes['data-username']?.trim() ?? '';
    // The date link is `/<user>/status/<id>#m` (see `getLink` in
    // `src/formatters.nim`); the id is the status id.
    final Element? dateLink = item.querySelector('span.tweet-date a');
    final String dateHref = dateLink?.attributes['href'] ?? '';
    final RegExpMatch? idMatch = RegExp(r'/status/(\d+)').firstMatch(dateHref);
    final int? id = int.tryParse(idMatch?.group(1) ?? '');
    if (id == null) return null;

    String handle = username;
    final String usernameText =
        item.querySelector('.fullname-and-username .username')?.text.trim() ??
        '';
    if (handle.isEmpty && usernameText.startsWith('@')) {
      handle = usernameText.substring(1);
    }
    if (handle.isEmpty) return null;

    final String text =
        item.querySelector('.tweet-content.media-body')?.text.trim() ?? '';
    final DateTime createdAt =
        _nitterDate(dateLink?.attributes['title']) ??
        DateTime.fromMillisecondsSinceEpoch(0);

    final List<int> stats = item
        .querySelectorAll('.tweet-stats .tweet-stat')
        .map((stat) {
          final String digits = stat.text.replaceAll(RegExp(r'[^0-9]'), '');
          return int.tryParse(digits) ?? 0;
        })
        .toList();
    // `renderStats` order: replies, retweets, likes, views.
    final int replies = stats.isNotEmpty ? stats[0] : 0;
    final int likes = stats.length > 2 ? stats[2] : 0;

    String? file;
    String? sample;
    String? preview;
    String ext = 'jpg';
    int width = 400;
    int height = 400;
    Map<String, String?>? variants;
    // Video first: `a.video-download` is the best mp4 (see
    // `getVideoDownloadUrl`), `video[poster]` its thumbnail.
    // All three can be relative (`/vid/…`, `/pic/…`) on a Nitter
    // instance that proxies media, so they are resolved against
    // the instance just like photos.
    final String videoUrl = _nitterAbsoluteUrl(
      item.querySelector('a.video-download')?.attributes['href'] ?? '',
      instance,
    );
    final String videoSource = _nitterAbsoluteUrl(
      item.querySelector('video source[type="video/mp4"]')?.attributes['src'] ??
          '',
      instance,
    );
    final String videoPoster = _nitterAbsoluteUrl(
      item.querySelector('video')?.attributes['poster'] ?? '',
      instance,
    );
    if (videoUrl.isNotEmpty) {
      file = videoUrl;
      ext = 'mp4';
      preview = videoPoster.isEmpty ? null : videoPoster;
      variants = {'${width}x$height': file};
    } else if (videoSource.isNotEmpty) {
      file = videoSource;
      ext = 'mp4';
      preview = videoPoster.isEmpty ? null : videoPoster;
      variants = {'${width}x$height': file};
    } else {
      // Photo: `a.still-image` is the orig URL, its `img` the
      // thumb (see `renderPhotoAttachment`). On a Nitter instance
      // that proxies media the href is relative
      // (`/pic/orig/media%2F….jpg`), so it is resolved against
      // the instance, and the small/medium variants are derived
      // from that `/pic/orig/…` path the way Nitter's own `<img>`
      // encodes them (see `_nitterPicVariantUrl`). A direct
      // `pbs.twimg.com` href keeps the old `?name=` rewriting.
      final Element? still = item.querySelector('a.still-image');
      final String? photoHref = still?.attributes['href'];
      if (photoHref != null && photoHref.isNotEmpty) {
        final String photoUrl = _nitterAbsoluteUrl(photoHref, instance);
        file = photoUrl;
        ext = _twitterMediaExtension(photoUrl);
        sample =
            _nitterPicVariantUrl(photoUrl, 'medium') ??
            twitterPreviewVariantUrl(photoUrl, 'medium');
        preview =
            _nitterPicVariantUrl(photoUrl, 'small') ??
            twitterPreviewVariantUrl(photoUrl, 'small');
      }
    }
    preview ??= file;

    return Post(
      id: id,
      file: file,
      sample: sample,
      preview: preview,
      width: width,
      height: height,
      ext: ext,
      size: 0,
      variants: variants,
      tags: {'general': _hashtagsOf(text)},
      uploaderId: 0,
      uploaderName: handle,
      createdAt: createdAt,
      updatedAt: null,
      score: likes,
      vote: null,
      isDeleted: false,
      rating: Rating.s,
      favCount: likes,
      isFavorited: false,
      commentCount: replies,
      description: text,
      sources: [twitterStatusUrl(handle, id)],
      pools: const [],
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable Nitter search item', {'error': e});
    return null;
  }
}

/// Resolves a pasted Twitter status link to the tweet it points
/// at, via FxTwitter — the same resolver the character gallery's
/// tag sync and manual references use (see
/// `syncCharacterTagsFromLink`). Returns the tweet's text, author,
/// media and `#hashtags` (as tags), or `null` when the link is not
/// a Twitter status link or the tweet is unavailable.
/// Fetches one tweet through FxTwitter, retrying the proxy's
/// transient/404 flap once. A 200 without a status is also retried
/// once; after that it is treated as deleted/protected and returns
/// `null`. Transport failures after the retry are rethrown.
Future<Post?> fetchTwitterStatusPost(
  Dio dio,
  int id, {
  CancelToken? cancelToken,
  TwitterRetryDelay? delay,
}) async {
  for (int attempt = 0; attempt < 2; attempt++) {
    final Response response = await fxTwitterGet(
      dio,
      '$fxTwitterApiBase/2/status/$id',
      cancelToken: cancelToken,
      delay: delay ?? Future.delayed,
    );
    final Map<String, dynamic> data = response.data as Map<String, dynamic>;
    final Map<String, dynamic>? status =
        data['status'] as Map<String, dynamic>?;
    if (status != null) return twitterPostFromStatus(status);
    if (attempt == 0) {
      await (delay ?? Future.delayed)(twitterFxRetryDelay);
    }
  }
  return null;
}

Future<
  ({
    String text,
    String handle,
    String? file,
    String? preview,
    List<String> tags,
  })?
>
resolveTwitterStatusLink(
  Dio dio,
  String link, {
  TwitterRetryDelay? delay,
}) async {
  final TwitterLink? parsed = parseTwitterLink(link);
  if (parsed == null || parsed.kind != 'status' || parsed.statusId == null) {
    return null;
  }
  final Post? post = await fetchTwitterStatusPost(
    dio,
    parsed.statusId!,
    delay: delay,
  );
  if (post == null || post.uploaderName == null) return null;
  return (
    text: post.description,
    handle: post.uploaderName!,
    file: post.file,
    preview: post.preview,
    tags: post.tags['general'] ?? const [],
  );
}

/// A Twitter list, as returned by Nitter's list search (`GET
/// {instance}/search?f=lists&q=...`).
///
/// Twitter has no comics, so the Pools page lists these instead
/// (see TWITTER.md). A list has no posts of its own: its timeline
/// lives at `GET {instance}/i/lists/{id}` and is parsed with
/// [twitterSearchPageFromHtml].
class TwitterList {
  const TwitterList({
    required this.id,
    required this.name,
    this.ownerHandle,
    this.ownerName,
    this.memberCount,
    this.description,
    this.bannerUrl,
  });

  /// The list id (a 64-bit snowflake, from the `/i/lists/<id>`
  /// link).
  final int id;

  /// The list name, e.g. `Furry & Animal Games`.
  final String name;

  /// The list owner's handle (without the `@`), or `null` when
  /// the search result carries no owner block — some lists in the
  /// fixture have none.
  final String? ownerHandle;

  /// The list owner's display name, or `null` with no owner block.
  final String? ownerName;

  /// The member count from the `· 281 members` label, or `null`
  /// when the result carries none.
  final int? memberCount;

  /// The list description, or `null` when the list has none.
  final String? description;

  /// The banner image URL, resolved against the instance (see
  /// [_nitterAbsoluteUrl]) — or `null` when the list has no
  /// banner. The banner is sometimes a `list_banner_img` proxy
  /// URL and sometimes a plain media image.
  final String? bannerUrl;
}

/// A parsed Nitter list-search page: the lists on it, and the
/// `cursor` of the "Load more" link when the page has one (the
/// next page is fetched with the same `q` plus `cursor=<cursor>`,
/// like [twitterSearchPageFromHtml]).
///
/// [instance] is the base URL of the Nitter instance the page was
/// fetched from: banner URLs are relative (`/pic/…`) and are
/// resolved against it (see [_nitterAbsoluteUrl]).
///
/// Selectors mirror the instance's own markup
/// (`src/views/search.nim` in the archived zedeus/nitter):
/// each list is `div.timeline-item.list-result`, with
/// `a.list-name.fullname[href="/i/lists/<id>"]`,
/// `span.list-members`, the owner in `.list-result-context`
/// (`a.fullname` + `a.username`), an optional
/// `.list-result-description`, and an `a.list-result-banner img`.
({List<TwitterList> lists, String? nextCursor}) twitterListsFromHtml(
  String html,
  String instance,
) {
  if (!isNitterTimelineHtml(html)) {
    throw const FormatException('Nitter page has no list timeline');
  }
  final Document doc = parse(html);
  final List<TwitterList> lists = doc
      .querySelectorAll('div.timeline-item.list-result')
      .map((item) => twitterListFromNitterItem(item, instance))
      .whereType<TwitterList>()
      .toList();
  String? nextCursor;
  final Element? moreLink = doc.querySelector(
    'div.show-more a[href*="cursor="]',
  );
  final String? href = moreLink?.attributes['href'];
  if (href != null && href.isNotEmpty) {
    nextCursor = Uri.tryParse(href)?.queryParameters['cursor'];
    if (nextCursor != null && nextCursor.isEmpty) nextCursor = null;
  }
  return (lists: lists, nextCursor: nextCursor);
}

/// One parsed Nitter list-search item
/// (`div.timeline-item.list-result`), or `null` when the item
/// cannot be parsed (no list id or no name — a malformed item
/// must not break the list).
///
/// [instance] is the base URL of the Nitter instance the page was
/// fetched from: the banner URL is relative (`/pic/…`) and is
/// resolved against it.
TwitterList? twitterListFromNitterItem(Element item, String instance) {
  try {
    // The list link is `/i/lists/<id>`; the id is the list id.
    final Element? nameLink = item.querySelector('a.list-name');
    final String listHref = nameLink?.attributes['href'] ?? '';
    final RegExpMatch? idMatch = RegExp(r'/i/lists/(\d+)').firstMatch(listHref);
    final int? id = int.tryParse(idMatch?.group(1) ?? '');
    if (id == null) return null;
    final String name = nameLink?.text.trim() ?? '';
    if (name.isEmpty) return null;

    // `· 281 members` — digits only.
    final String membersText = item.querySelector('.list-members')?.text ?? '';
    final String digits = membersText.replaceAll(RegExp(r'[^0-9]'), '');
    final int? memberCount = int.tryParse(digits);

    // The owner block is absent on some lists (2 of 9 in the
    // fixture), so the handle and display name are optional. The
    // handle comes from the `@handle` text first, else from the
    // owner's profile link (`/<handle>`).
    final Element? ownerNameLink = item.querySelector(
      '.list-result-context a.fullname',
    );
    final Element? ownerHandleLink = item.querySelector(
      '.list-result-context a.username',
    );
    String? ownerHandle = ownerHandleLink?.text.trim();
    if (ownerHandle != null && ownerHandle.startsWith('@')) {
      ownerHandle = ownerHandle.substring(1);
    }
    if (ownerHandle == null || ownerHandle.isEmpty) {
      final String ownerHref =
          ownerNameLink?.attributes['href'] ??
          ownerHandleLink?.attributes['href'] ??
          '';
      final List<String> segments = ownerHref
          .split('/')
          .where((segment) => segment.isNotEmpty)
          .toList();
      ownerHandle = segments.isEmpty ? null : segments.first;
    }
    if (ownerHandle != null && ownerHandle.isEmpty) ownerHandle = null;
    final String? ownerName = ownerNameLink?.text.trim().nullWhenEmpty;

    final String? description = item
        .querySelector('.list-result-description')
        ?.text
        .trim()
        .nullWhenEmpty;

    final String bannerSrc =
        item.querySelector('a.list-result-banner img')?.attributes['src'] ?? '';
    final String bannerUrl = _nitterAbsoluteUrl(bannerSrc, instance);
    return TwitterList(
      id: id,
      name: name,
      ownerHandle: ownerHandle,
      ownerName: ownerName,
      memberCount: memberCount,
      description: description,
      bannerUrl: bannerUrl.isEmpty ? null : bannerUrl,
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable Nitter list item', {'error': e});
    return null;
  }
}

/// Parses HTML text into a [Document]. Separated for tests.
Document twitterParseHtml(String html) => parse(html);
