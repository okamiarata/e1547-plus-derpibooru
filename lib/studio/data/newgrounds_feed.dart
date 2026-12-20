import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/feed_parser.dart';

/// §695: the Newgrounds user/social feed
/// (https://www.newgrounds.com/social, Okami 2026-12-18)
/// in Feeds, like the SoFurry follows feed and the
/// FurAffinity watched feed. The page is personalized by
/// the signed-in account's follows, so it needs a saved
/// Newgrounds website session (guest + optional web
/// session preset, no API key exists to ask for); the
/// cookie travels only to www.newgrounds.com. Without a
/// session the feed errors honestly with a sign-in path —
/// never a silent empty feed and never the public RSS
/// dressed up as the user feed (the five official RSS
/// feeds stay their own recommendations).
///
/// Honest limit: newgrounds.com is not readable from the
/// dev VM (domain blocked for fetching), so the parser is
/// tolerant by construction — submission anchors
/// (portal/art/audio/bbs/news-post) with the thumbnail,
/// author link and date read from the card around each
/// anchor — and the real page shape is proven on the
/// tablet. If it answers differently there, a sanitized
/// HAR of /social wires the exact shape. Like/bookmark
/// are the local Feeds marks; no origin like is invented.
const String newgroundsSocialFeedUrl = 'newgrounds://social';

bool isNewgroundsSocialFeedUrl(String url) =>
    url.trim() == newgroundsSocialFeedUrl;

const String newgroundsSocialFeedTitle = 'Newgrounds Social';

/// §697 HAR: favourite-artists movies feed.
const String newgroundsFavouritesFeedUrl = 'newgrounds://favourites';
bool isNewgroundsFavouritesFeedUrl(String url) =>
    url.trim() == newgroundsFavouritesFeedUrl;
bool isNewgroundsUserFeedUrl(String url) =>
    isNewgroundsSocialFeedUrl(url) || isNewgroundsFavouritesFeedUrl(url);
const String newgroundsFavouritesFeedTitle = 'Newgrounds Favourites';
const String newgroundsFavouritesPageUrl =
    'https://www.newgrounds.com/social/feeds/show/favorite-artists-movies';

const String newgroundsSocialPageUrl = 'https://www.newgrounds.com/social';

/// The saved website-session cookie of a Newgrounds
/// identity, or null. CookieCapturePage stores it in the
/// `Cookie` header.
String? newgroundsWebsiteCookie(Map<String, String>? headers) {
  if (headers == null) return null;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie' && entry.value.trim().isNotEmpty) {
      return entry.value.trim();
    }
  }
  return null;
}

/// Whether [headers] carry a plausible Newgrounds login
/// cookie — a guest/bot-check jar (Cloudflare/analytics/
/// consent only) is not a sign-in.
bool hasNewgroundsSession(Map<String, String>? headers) {
  final String? cookie = newgroundsWebsiteCookie(headers);
  if (cookie == null) return false;
  for (final String pair in cookie.split(';')) {
    final int split = pair.indexOf('=');
    if (split <= 0) continue;
    final String name = pair.substring(0, split).trim().toLowerCase();
    final String value = pair.substring(split + 1).trim();
    if (value.isEmpty ||
        name.startsWith('cf_') ||
        name.startsWith('__cf') ||
        name.startsWith('_ga') ||
        name.startsWith('_gid') ||
        name.contains('consent') ||
        name.contains('locale') ||
        name.contains('theme') ||
        name.contains('language')) {
      continue;
    }
    return true;
  }
  return false;
}

String _unescape(String value) => value
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .trim();

String _stripTags(String html) => _unescape(
  html.replaceAll(RegExp(r'<[^>]+>'), ' '),
).replaceAll(RegExp(r'\s+'), ' ').trim();

String _escapeHtml(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String? _attr(String tag, String name) {
  final RegExpMatch? match = RegExp(
    '$name\\s*=\\s*"([^"]*)"',
    caseSensitive: false,
  ).firstMatch(tag);
  final String? value = match?.group(1)?.trim();
  return value == null || value.isEmpty ? null : _unescape(value);
}

String _absolute(String url) {
  if (url.startsWith('//')) return 'https:$url';
  if (url.startsWith('/')) return 'https://www.newgrounds.com$url';
  return url;
}

/// One submission anchor on the social page: the canonical
/// link, its kind tag and where the anchor sits, so the
/// card around it can be read for thumbnail/author/date.
class _Anchor {
  const _Anchor(
    this.link,
    this.kind,
    this.tag,
    this.start,
    this.end,
    this.inner,
  );

  final String link;
  final FeedItemKind kind;
  final String tag;
  final int start;
  final int end;
  final String inner;
}

final RegExp _anchorPattern = RegExp(
  r'<a\b[^>]*href="([^"]+)"[^>]*>(.*?)</a>',
  dotAll: true,
  caseSensitive: false,
);

_Anchor? _submissionAnchor(RegExpMatch match) {
  final String href = _unescape(match.group(1) ?? '');
  final Uri? uri = Uri.tryParse(_absolute(href));
  if (uri == null) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'newgrounds.com' && !host.endsWith('.newgrounds.com')) {
    return null;
  }
  final String path = uri.path;
  final (FeedItemKind, String)? kind = switch (path) {
    _ when RegExp(r'^/portal/view/\d+').hasMatch(path) => (
      FeedItemKind.video,
      'portal',
    ),
    _ when RegExp(r'^/art/view/[^/]+/[^/]+').hasMatch(path) => (
      FeedItemKind.article,
      'art',
    ),
    _ when RegExp(r'^/audio/listen/\d+').hasMatch(path) => (
      FeedItemKind.audio,
      'audio',
    ),
    _ when RegExp(r'^/bbs/topic/\d+').hasMatch(path) => (
      FeedItemKind.article,
      'bbs',
    ),
    _ when RegExp(r'^/news/post/\d+').hasMatch(path) => (
      FeedItemKind.article,
      'news',
    ),
    _ => null,
  };
  if (kind == null) return null;
  return _Anchor(
    'https://$host$path',
    kind.$1,
    kind.$2,
    match.start,
    match.end,
    match.group(2) ?? '',
  );
}

String? _cardImage(String segment) {
  String? fallback;
  for (final RegExpMatch img in RegExp(
    r'<img\b[^>]*>',
    caseSensitive: false,
  ).allMatches(segment)) {
    final String tag = img.group(0)!;
    final String? src =
        _attr(tag, 'data-src') ??
        _attr(tag, 'src') ??
        _attr(tag, 'data-original');
    if (src == null || src.startsWith('data:')) continue;
    final String lower = src.toLowerCase();
    if (lower.contains('avatar') ||
        lower.contains('/icons/') ||
        lower.contains('logo') ||
        lower.endsWith('.svg')) {
      continue;
    }
    final String absolute = _absolute(src);
    if (lower.contains('ngfiles.com') || lower.contains('ungrounded.net')) {
      return absolute;
    }
    fallback ??= absolute;
  }
  return fallback;
}

({String? name, String? url, String? avatar}) _cardAuthor(String segment) {
  for (final RegExpMatch match in _anchorPattern.allMatches(segment)) {
    final String href = _unescape(match.group(1) ?? '');
    final Uri? uri = Uri.tryParse(_absolute(href));
    if (uri == null) continue;
    final String host = uri.host.toLowerCase();
    if (!host.endsWith('.newgrounds.com') || host == 'www.newgrounds.com') {
      continue;
    }
    if (uri.path != '/' && uri.path.isNotEmpty) continue;
    final String user = host.substring(
      0,
      host.length - '.newgrounds.com'.length,
    );
    if (user.isEmpty) continue;
    String? avatar;
    for (final RegExpMatch img in RegExp(
      r'<img\b[^>]*>',
      caseSensitive: false,
    ).allMatches(segment)) {
      final String? src = _attr(img.group(0)!, 'src');
      if (src != null && src.toLowerCase().contains('avatar')) {
        avatar = _absolute(src);
        break;
      }
    }
    return (name: user, url: 'https://$host', avatar: avatar);
  }
  return (name: null, url: null, avatar: null);
}

DateTime? _cardDate(String segment) {
  final String? datetime = RegExp(
    r'datetime="([^"]+)"',
    caseSensitive: false,
  ).firstMatch(segment)?.group(1);
  final DateTime? parsed = datetime == null
      ? null
      : DateTime.tryParse(datetime);
  if (parsed != null) return parsed;
  final String? unix = RegExp(
    r'data-(?:time|timestamp)="(\d{9,})"',
    caseSensitive: false,
  ).firstMatch(segment)?.group(1);
  final int? seconds = unix == null ? null : int.tryParse(unix);
  return seconds == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
}

/// The social page's submission cards as feed items,
/// deduped by canonical link, in served order. [nsfw] is
/// the subscription's own mark; a card the page itself
/// marks adult/mature is NSFW either way.
List<FeedItem> parseNewgroundsSocialFeed(
  String html, {
  bool nsfw = false,
  String feedTitle = newgroundsSocialFeedTitle,
  String feedUrl = newgroundsSocialFeedUrl,
}) {
  final List<_Anchor> anchors = [
    for (final RegExpMatch match in _anchorPattern.allMatches(html))
      if (_submissionAnchor(match) != null) _submissionAnchor(match)!,
  ];
  final List<FeedItem> items = [];
  final Set<String> seen = {};
  for (int i = 0; i < anchors.length; i++) {
    final _Anchor anchor = anchors[i];
    if (!seen.add(anchor.link)) continue;
    // The card around the anchor: from the previous
    // submission anchor to the next one, bounded, so the
    // thumbnail/author/date read belong to this card.
    final int from = i == 0
        ? (anchor.start - 2000).clamp(0, html.length)
        : anchors[i - 1].end;
    final int to = i + 1 < anchors.length
        ? anchors[i + 1].start
        : (anchor.end + 2000).clamp(0, html.length);
    final String segment = html.substring(from, to);
    final String? image = _cardImage(segment);
    final author = _cardAuthor(segment);
    String title = _stripTags(anchor.inner);
    if (title.isEmpty) {
      // The thumbnail's alt, wherever it sits in the card
      // (the author avatar usually comes first, alt-less).
      for (final String source in [anchor.inner, segment]) {
        for (final RegExpMatch img in RegExp(
          r'<img\b[^>]*>',
          caseSensitive: false,
        ).allMatches(source)) {
          final String? alt = _attr(img.group(0)!, 'alt');
          if (alt != null && alt.isNotEmpty) {
            title = alt;
            break;
          }
        }
        if (title.isNotEmpty) break;
      }
    }
    if (title.isEmpty) {
      final String slug = Uri.parse(anchor.link).pathSegments.last;
      title = slug.replaceAll(RegExp(r'[-_]+'), ' ').trim();
      if (title.isEmpty || RegExp(r'^\d+$').hasMatch(title)) {
        title = 'Newgrounds ${anchor.tag} $slug';
      }
    }
    final String lower = segment.toLowerCase();
    final bool adult =
        lower.contains('rating-a') ||
        lower.contains('>adult<') ||
        lower.contains('>mature<');
    final StringBuffer content = StringBuffer();
    if (image != null) {
      content.write('<p><img src="${_escapeHtml(image)}" alt=""></p>');
    }
    if (author.name != null) {
      content.write(
        '<p>by <a href="${_escapeHtml(author.url!)}">'
        '${_escapeHtml(author.name!)}</a></p>',
      );
    }
    content.write(
      '<p><a href="${_escapeHtml(anchor.link)}">'
      'Open on Newgrounds</a></p>',
    );
    items.add(
      FeedItem(
        title: title,
        link: anchor.link,
        summary: author.name == null ? null : 'by ${author.name}',
        content: content.toString(),
        imageUrl: image,
        published: _cardDate(segment),
        discoveredAt: DateTime.now().subtract(Duration(seconds: items.length)),
        kind: anchor.kind,
        tags: ['newgrounds', anchor.tag],
        nsfw: nsfw || adult,
        feedTitle: feedTitle,
        feedUrl: feedUrl,
        authorName: author.name,
        authorAvatarUrl: author.avatar,
        authorUrl: author.url,
      ),
    );
  }
  return items;
}

/// Whether [html] is the signed-out wall instead of the
/// user feed: a login form and no submission cards.
bool newgroundsSocialIsLoginWall(String html) {
  final String lower = html.toLowerCase();
  final bool loginForm =
      lower.contains('type="password"') ||
      lower.contains("type='password'") ||
      lower.contains('/login');
  return loginForm && parseNewgroundsSocialFeed(html).isEmpty;
}

/// Fetches the signed-in user feed. Throws a readable
/// [FeedParseException] when there is no saved session,
/// the session expired into the login wall, or the page
/// serves no readable cards — never a silent empty feed.
Future<List<FeedItem>> fetchNewgroundsSocialFeed({
  required Map<String, String>? headers,
  Dio? dio,
  bool nsfw = false,
  bool favourites = false,
}) async {
  if (!hasNewgroundsSession(headers)) {
    throw const FeedParseException(
      'Sign in on Newgrounds first: add your Newgrounds '
      'source/account, connect the website session and '
      'save it manually with the checkmark. The social '
      'feed is personalized by your follows.',
    );
  }
  final Dio client = dio ?? Dio();
  final Response<String> response;
  try {
    response = await client.get<String>(
      favourites ? newgroundsFavouritesPageUrl : newgroundsSocialPageUrl,
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          HttpHeaders.cookieHeader: newgroundsWebsiteCookie(headers),
          HttpHeaders.userAgentHeader:
              'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
          HttpHeaders.acceptHeader:
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        },
      ),
    );
  } on DioException catch (error) {
    final int? status = error.response?.statusCode;
    // §711: session confirmed, favourites page 404 —
    // fall back to the signed-in social page (both HAR
    // routes) instead of a bare 404.
    if (favourites && status == 404) {
      return fetchNewgroundsSocialFeed(headers: headers, dio: dio, nsfw: nsfw);
    }
    throw FeedParseException(
      status == 401 || status == 403
          ? 'Newgrounds refused the saved session (HTTP $status). '
                'Reconnect the website session from your '
                'Newgrounds account and try again.'
          : status == 404
          ? 'Newgrounds answered 404 with the saved '
                'session. Reconnect the website session '
                'from your Newgrounds account and try again.'
          : 'Newgrounds social feed could not load'
                '${status == null ? '' : ' (HTTP $status)'}.',
    );
  }
  final int? status = response.statusCode;
  if (status != null && (status < 200 || status >= 300)) {
    throw FeedParseException(
      'Newgrounds social feed answered with HTTP $status. '
      'Reconnect the website session from your Newgrounds '
      'account and try again.',
    );
  }
  final String html = response.data ?? '';
  if (newgroundsSocialIsLoginWall(html)) {
    throw const FeedParseException(
      'Newgrounds session expired: the social page answered '
      'with the sign-in form. Reconnect the website session '
      'from your Newgrounds account (save manually with the '
      'checkmark) and try again.',
    );
  }
  final List<FeedItem> items = parseNewgroundsSocialFeed(
    html,
    nsfw: nsfw,
    feedTitle: favourites
        ? newgroundsFavouritesFeedTitle
        : newgroundsSocialFeedTitle,
    feedUrl: favourites ? newgroundsFavouritesFeedUrl : newgroundsSocialFeedUrl,
  );
  if (items.isEmpty) {
    throw const FeedParseException(
      'Newgrounds social feed served no readable submission '
      'cards. If the page looks right in the browser, a '
      'sanitized HAR of newgrounds.com/social wires its '
      'exact shape.',
    );
  }
  return items;
}
