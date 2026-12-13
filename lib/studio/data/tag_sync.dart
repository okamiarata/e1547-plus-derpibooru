import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// The stored FurAffinity website session cookies (`a` + `b`) of the
/// first signed-in FurAffinity identity, as one `Cookie` header
/// value, or `null` when no FurAffinity account has a session.
/// Tag sync sends them when fetching a FurAffinity submission page:
/// public submissions usually load without, but Cloudflare may
/// still demand the session.
Future<String?> furAffinitySessionCookie(BuildContext context) async {
  final List<Identity> identities = await context.read<IdentityClient>().all();
  for (final Identity identity in identities) {
    if (!isFurAffinityHost(identity.host)) continue;
    if (!hasFurAffinitySession(identity.headers)) continue;
    final Map<String, String> cookies = furAffinitySessionCookies(
      identity.headers,
    );
    if (cookies.isEmpty) continue;
    return cookies.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('; ');
  }
  return null;
}

/// The stored Tailspace website session cookie of the first
/// signed-in Tailspace identity, or `null`. Feed/link
/// resolution reads the post detail the same way Gallery does
/// (with the session), never as a guest that can be served a
/// login shell and then fall back to an embedded browser.
Future<String?> tailspaceSessionCookie(BuildContext context) async {
  final List<Identity> identities = await context.read<IdentityClient>().all();
  Identity? match;
  for (final Identity identity in identities) {
    if (!isTailspaceHost(identity.host)) continue;
    if (match == null ||
        (identity.username != null &&
            customHostCookieHeader(identity.headers) != null) ||
        (match.username == null && identity.username != null)) {
      match = identity;
    }
  }
  return customHostCookieHeader(match?.headers);
}

/// Tags synced from a publication where the character already
/// appears, so the user does not have to type them by hand.
///
/// Supported links (anything else throws [CharacterTagSyncException]):
/// - Philomena (Derpibooru, Tantabus, Furbooru):
///   `…/images/<id>` → `GET /api/v1/json/images/<id>`, `tags`.
/// - e621 family (e621, e926, blep.art): `…/posts/<id>` →
///   `GET /posts/<id>.json`, the `tags` category map flattened.
/// - FurAffinity: `…/view/<id>` → the submission page's keywords,
///   parsed with the FA adapter's selectors (pass the stored FA
///   session cookies as `furAffinityCookie` when the account has
///   them — public submissions usually load without, but
///   Cloudflare may still demand the session).
/// - Twitter / X: `…/status/<id>` → the tweet's `#hashtags`, via
///   the FxTwitter proxy (see [resolveTwitterStatusLink]).
///
/// The fetch uses a plain browser-like Dio (no identity attached):
/// the link's host may differ from the active source, and the
/// public post endpoints need no auth.
class CharacterTagSyncException implements Exception {
  const CharacterTagSyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A parsed publication link: which site it is on and which post.
typedef CharacterPublicationLink = ({String host, String kind, int id});

/// Parses a publication link into its host, site kind
/// (`philomena`, `e621`, `furaffinity` or `twitter`) and post id,
/// or `null` when the link is not a supported publication.
CharacterPublicationLink? parseCharacterPublicationLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = _hostName(uri.host);
  // Twitter status links have three path segments (`/<user>/status/
  // <id>`, or `/i/status/<id>`), so they are checked before the
  // two-segment parse below.
  final TwitterLink? twitter = parseTwitterLink(link);
  if (twitter != null && twitter.kind == 'status' && twitter.statusId != null) {
    return (host: 'x.com', kind: 'twitter', id: twitter.statusId!);
  }
  final BlueskyLink? bluesky = parseBlueskyLink(link);
  if (bluesky != null &&
      bluesky.kind == 'post' &&
      bluesky.handle != null &&
      bluesky.rkey != null) {
    return (
      host: 'bsky.app',
      kind: 'bluesky',
      id: registerBlueskyPostRef(
        BlueskyPostRef(handle: bluesky.handle, rkey: bluesky.rkey),
      ),
    );
  }
  final PixivLink? pixiv = parsePixivLink(link);
  if (pixiv != null && (pixiv.kind == 'artwork' || pixiv.kind == 'novel')) {
    return (
      host: 'pixiv.net',
      kind: 'pixiv',
      id: pixiv.kind == 'novel' ? pixivNovelPostId(pixiv.id) : pixiv.id,
    );
  }
  final RedditLink? reddit = parseRedditLink(link);
  if (reddit != null && reddit.kind == 'post' && reddit.numericPostId != null) {
    return (host: 'reddit.com', kind: 'reddit', id: reddit.numericPostId!);
  }
  final AnthroArtLink? anthroArt = parseAnthroArtLink(link);
  if (anthroArt != null &&
      anthroArt.kind == 'post' &&
      anthroArt.postId != null) {
    return (host: 'anthro.art', kind: 'anthroart', id: anthroArt.postId!);
  }
  final Rule34Link? rule34 = parseRule34Link(link);
  if (rule34 != null && rule34.kind == 'post' && rule34.postId != null) {
    return (host: 'rule34.xxx', kind: 'rule34', id: rule34.postId!);
  }
  final InkbunnyLink? inkbunny = parseInkbunnyLink(link);
  if (inkbunny != null && inkbunny.kind == 'post' && inkbunny.postId != null) {
    return (host: 'inkbunny.net', kind: 'inkbunny', id: inkbunny.postId!);
  }
  final WeasylLink? weasyl = parseWeasylLink(link);
  if (weasyl != null && weasyl.kind == 'post' && weasyl.postId != null) {
    return (host: 'weasyl.com', kind: 'weasyl', id: weasyl.postId!);
  }
  final ItakuLink? itaku = parseItakuLink(link);
  if (itaku != null &&
      (itaku.kind == 'image' || itaku.kind == 'post') &&
      itaku.postId != null) {
    return (
      host: 'itaku.ee',
      kind: 'itaku',
      id: itaku.kind == 'post' ? -itaku.postId! : itaku.postId!,
    );
  }
  final FursuitDbLink? fursuitDb = parseFursuitDbLink(link);
  if (fursuitDb != null &&
      fursuitDb.kind == 'suit' &&
      fursuitDb.suitId != null) {
    return (host: 'db.fursuit.me', kind: 'fursuitdb', id: fursuitDb.suitId!);
  }
  final BoothLink? booth = parseBoothLink(link);
  if (booth != null && booth.kind == 'item' && booth.itemId != null) {
    return (host: 'booth.pm', kind: 'booth', id: booth.itemId!);
  }
  final WildDreamLink? wildDream = parseWildDreamLink(link);
  if (wildDream != null &&
      wildDream.kind == 'post' &&
      wildDream.postId != null) {
    return (host: 'wilddream.net', kind: 'wilddream', id: wildDream.postId!);
  }
  final SoFurryLink? soFurry = parseSoFurryLink(link);
  if (soFurry != null && soFurry.kind == 'post') {
    return (
      host: 'sofurry.com',
      kind: 'sofurry',
      id: registerSoFurryPostRef(
        SoFurryPostRef(submissionId: soFurry.submissionId!),
      ),
    );
  }
  final TailspaceLink? tailspace = parseTailspaceLink(link);
  if (tailspace != null && tailspace.kind == 'comic') {
    return (
      host: 'tailspace.com',
      kind: 'tailspace',
      id: registerTailspaceComicLink(link),
    );
  }
  // A browse post (`/artist/<name>/post/<id>`) is a publication
  // too: without this the feed card fell back to the embedded
  // browser reader instead of the Gallery detail (phone
  // evidence 2026-12-11; the same post opened fine in Gallery).
  if (tailspace != null &&
      tailspace.kind == 'post' &&
      tailspace.postId != null) {
    final int synthetic = tailspacePostSyntheticId(tailspace.postId!);
    registerTailspacePostUrl(synthetic, tailspace.url);
    return (host: 'tailspace.com', kind: 'tailspace', id: synthetic);
  }
  // DeviantArt deviation (phone 2026-12-11): the Watch feed
  // loaded, but its cards fell back to the embedded-browser
  // reader because DeviantArt was missing here — the same
  // post opens in Gallery. Register the canonical URL so
  // the oEmbed detail and Browse/Copy keep the exact link.
  final DeviantArtLink? deviantArt = parseDeviantArtLink(link);
  if (deviantArt != null &&
      deviantArt.kind == 'deviation' &&
      deviantArt.deviationId != null) {
    registerDeviantArtCanonicalUrl(deviantArt.deviationId!, link);
    return (
      host: 'deviantart.com',
      kind: 'deviantart',
      id: deviantArt.deviationId!,
    );
  }
  // §195: Commissions / Shop Custom Host posts (Artist
  // Alley, FurYCH, YCH.art, Commissions.gg, YCH.Commishes,
  // Commiss.io, VGen, FurForge) are publications too, so
  // their links resolve to the post image everywhere the
  // shared resolver runs (covers, Wishlist images/examples).
  final CustomHostLink? customHost = parseCustomHostLink(link);
  if (customHost != null && customHost.kind == 'post') {
    return (
      host: customHost.source.host,
      kind: 'customhost',
      id: customHost.postId,
    );
  }
  final FurPicLink? furPic = parseFurPicLink(link);
  if (furPic != null) {
    registerFurPicPicture(furPic.snowflake);
    return (host: 'furpic.net', kind: 'furpic', id: furPic.postId);
  }
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length < 2) return null;
  final int? id = int.tryParse(segments[1]);
  if (id == null) return null;
  if (philomenaHosts.contains(host) && segments[0] == 'images') {
    return (host: host, kind: 'philomena', id: id);
  }
  if (_e621Hosts.contains(host) && segments[0] == 'posts') {
    return (host: host, kind: 'e621', id: id);
  }
  if (host == 'furaffinity.net' && segments[0] == 'view') {
    return (host: host, kind: 'furaffinity', id: id);
  }
  return null;
}

/// The result of a tag sync: the tags, the host they came from and
/// the link they were synced from.
class CharacterTagSyncResult {
  const CharacterTagSyncResult({
    required this.tags,
    required this.source,
    required this.link,
  });

  final List<String> tags;

  final String source;

  final String link;
}

/// Fetches the tags of the publication at [link].
Future<CharacterTagSyncResult> syncCharacterTagsFromLink(
  String link, {
  String? furAffinityCookie,
}) async {
  final CharacterPublicationLink? parsed = parseCharacterPublicationLink(link);
  if (parsed == null) {
    throw const CharacterTagSyncException(
      'That link is not a Derpibooru, e621, blep.art, FurAffinity, '
      'Twitter, Bluesky, Pixiv, Reddit, anthro.art, '
      'db.fursuit.me, Tailspace, FurPic, WildDream or '
      'DeviantArt post.',
    );
  }
  final Dio dio = Dio(
    BaseOptions(
      headers: {
        HttpHeaders.userAgentHeader: _browserUserAgent,
        if (furAffinityCookie != null)
          HttpHeaders.cookieHeader: furAffinityCookie,
      },
      connectTimeout: const Duration(seconds: 30),
      sendTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );
  try {
    switch (parsed.kind) {
      case 'philomena':
        final Response response = await dio.get(
          'https://${parsed.host}/api/v1/json/images/${parsed.id}',
        );
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;
        final List<Object?> tags =
            (data['image'] as Map<String, dynamic>?)?['tags'] as List? ?? [];
        // Philomena tag names carry spaces ("pinkie pie"); the app's
        // tag input and searches use underscores, so sync stores the
        // underscored form (the detail page shows them spaced again).
        return CharacterTagSyncResult(
          tags: tags.map((tag) => tag.toString().replaceAll(' ', '_')).toList(),
          source: parsed.host,
          link: link,
        );
      case 'e621':
        final Response response = await dio.get(
          'https://${parsed.host}/posts/${parsed.id}.json',
        );
        return CharacterTagSyncResult(
          tags: flattenE621PostTags(response.data as Map<String, dynamic>),
          source: parsed.host,
          link: link,
        );
      case 'furaffinity':
        final Response response = await dio.get(
          'https://${parsed.host}/view/${parsed.id}',
          options: Options(responseType: ResponseType.plain),
        );
        final List<String> tags = furAffinitySubmissionTagsFromHtml(
          response.data as String,
        );
        if (tags.isEmpty) {
          throw const CharacterTagSyncException(
            'No keywords found on that submission — it may be hidden, '
            'or the page did not load (FurAffinity may be asking for '
            'a browser check).',
          );
        }
        return CharacterTagSyncResult(
          tags: tags,
          source: parsed.host,
          link: link,
        );
      case 'twitter':
        final resolved = await resolveTwitterStatusLink(dio, link);
        if (resolved == null) {
          throw const CharacterTagSyncException(
            'That tweet is unavailable (deleted, protected, or the '
            'FxTwitter proxy could not read it).',
          );
        }
        if (resolved.tags.isEmpty) {
          throw const CharacterTagSyncException(
            'No hashtags found on that tweet — the tweet has no tags '
            'to sync.',
          );
        }
        return CharacterTagSyncResult(
          tags: resolved.tags,
          source: parsed.host,
          link: link,
        );
      case 'bluesky':
        final BlueskyPostView? view = await fetchBlueskyPostByLink(dio, link);
        if (view == null) {
          throw const CharacterTagSyncException(
            'That Bluesky post is unavailable (deleted or blocked).',
          );
        }
        final List<String> tags = view.post.tags['general'] ?? const [];
        if (tags.isEmpty) {
          throw const CharacterTagSyncException(
            'No hashtags found on that Bluesky post — the post has '
            'no tags to sync.',
          );
        }
        return CharacterTagSyncResult(
          tags: tags,
          source: parsed.host,
          link: link,
        );
      case 'pixiv':
        final Post? post = await fetchPixivPostByLink(dio, link);
        if (post == null) {
          throw const CharacterTagSyncException(
            'That Pixiv artwork is unavailable.',
          );
        }
        final List<String> tags = post.tags['general'] ?? const [];
        if (tags.isEmpty) {
          throw const CharacterTagSyncException(
            'No tags found on that Pixiv artwork.',
          );
        }
        return CharacterTagSyncResult(
          tags: tags,
          source: parsed.host,
          link: link,
        );
      case 'anthroart':
        // anthro.art does not expose per-post tags to guests
        // (searchable, but absent from the detail page and its
        // JSON), so there is nothing honest to sync: the title,
        // author and community are not tags and are not
        // invented into tags here.
        final Post? post = await fetchAnthroArtPostByLink(dio, link);
        if (post == null) {
          throw const CharacterTagSyncException(
            'That anthro.art post is unavailable.',
          );
        }
        throw const CharacterTagSyncException(
          'anthro.art does not expose per-post tags, so there '
          'are no tags to sync from that post.',
        );
      case 'rule34':
        throw const CharacterTagSyncException(
          'Rule34 tags need your own API key in the Rule34 '
          'source; open the post there instead.',
        );
      case 'inkbunny':
        final Post? post = await fetchInkbunnyPostByLink(dio, link);
        if (post == null) {
          throw const CharacterTagSyncException(
            'That Inkbunny submission is unavailable.',
          );
        }
        final List<String> tags = post.tags['general'] ?? const [];
        if (tags.isEmpty) {
          throw const CharacterTagSyncException(
            'No tags found on that Inkbunny submission.',
          );
        }
        return CharacterTagSyncResult(
          tags: tags,
          source: parsed.host,
          link: link,
        );
      case 'weasyl':
        final Post? post = await fetchWeasylPostByLink(dio, link);
        if (post == null) {
          throw const CharacterTagSyncException(
            'That Weasyl submission is unavailable.',
          );
        }
        final List<String> tags = post.tags['general'] ?? const [];
        if (tags.isEmpty) {
          throw const CharacterTagSyncException(
            'No tags found on that Weasyl submission.',
          );
        }
        return CharacterTagSyncResult(
          tags: tags,
          source: parsed.host,
          link: link,
        );
      case 'itaku':
        final Post? post = await fetchItakuPostByLink(dio, link);
        if (post == null) {
          throw const CharacterTagSyncException(
            'That Itaku submission is unavailable.',
          );
        }
        final List<String> tags = post.tags['general'] ?? const [];
        if (tags.isEmpty) {
          throw const CharacterTagSyncException(
            'No tags found on that Itaku submission.',
          );
        }
        return CharacterTagSyncResult(
          tags: tags,
          source: parsed.host,
          link: link,
        );
      case 'fursuitdb':
        // Tags are built from the suit fields (species,
        // builders, special types): sync those, flattened.
        final Post? post = await fetchFursuitDbPostByLink(dio, link);
        if (post == null) {
          throw const CharacterTagSyncException('That fursuit is unavailable.');
        }
        final List<String> tags = [];
        final Set<String> seen = {};
        for (final List<String> category in post.tags.values) {
          for (final String tag in category) {
            if (seen.add(tag)) tags.add(tag);
          }
        }
        if (tags.isEmpty) {
          throw const CharacterTagSyncException(
            'No species or builder tags found on that fursuit.',
          );
        }
        return CharacterTagSyncResult(
          tags: tags,
          source: parsed.host,
          link: link,
        );
      case 'tailspace':
        final Post? post = await fetchTailspacePostByLink(dio, link);
        if (post == null) {
          throw const CharacterTagSyncException(
            'That Tailspace comic is unavailable.',
          );
        }
        final List<String> tags = [];
        final Set<String> seen = {};
        for (final List<String> category in post.tags.values) {
          for (final String tag in category) {
            if (seen.add(tag)) tags.add(tag);
          }
        }
        if (tags.isEmpty) {
          throw const CharacterTagSyncException(
            'No tags found on that Tailspace comic.',
          );
        }
        return CharacterTagSyncResult(
          tags: tags,
          source: parsed.host,
          link: link,
        );
      case 'furpic':
        final Post? post = await fetchFurPicPostByLink(dio, link);
        if (post == null) {
          throw const CharacterTagSyncException(
            'That FurPic picture is unavailable.',
          );
        }
        final List<String> tags = [
          ...(post.tags['character'] ?? const []),
          ...(post.tags['artist'] ?? const []),
        ];
        if (tags.isEmpty) {
          throw const CharacterTagSyncException(
            'No character or artist tags found on that '
            'FurPic picture.',
          );
        }
        return CharacterTagSyncResult(
          tags: tags,
          source: parsed.host,
          link: link,
        );
      case 'wilddream':
        final Post? post = await fetchWildDreamPostByLink(dio, link);
        if (post == null) {
          throw const CharacterTagSyncException(
            'That WildDream post is unavailable.',
          );
        }
        final List<String> tags = post.tags['general'] ?? const [];
        if (tags.isEmpty) {
          throw const CharacterTagSyncException(
            'No tags found on that WildDream post.',
          );
        }
        return CharacterTagSyncResult(
          tags: tags,
          source: parsed.host,
          link: link,
        );
      case 'sofurry':
        final Post? post = await fetchSoFurryPostByLink(dio, link);
        if (post == null) {
          throw const CharacterTagSyncException(
            'That SoFurry submission is unavailable.',
          );
        }
        final List<String> tags = post.tags['general'] ?? const [];
        if (tags.isEmpty) {
          throw const CharacterTagSyncException(
            'No tags found on that SoFurry submission.',
          );
        }
        return CharacterTagSyncResult(
          tags: tags,
          source: parsed.host,
          link: link,
        );
      case 'reddit':
        final Post? post = await fetchRedditPostByLink(dio, link);
        if (post == null) {
          throw const CharacterTagSyncException(
            'That Reddit post is unavailable.',
          );
        }
        final List<String> tags = post.tags['general'] ?? const [];
        if (tags.isEmpty) {
          throw const CharacterTagSyncException(
            'No subreddit/flair tags found on that Reddit post.',
          );
        }
        return CharacterTagSyncResult(
          tags: tags,
          source: parsed.host,
          link: link,
        );
    }
  } on DioException catch (e) {
    throw CharacterTagSyncException(_dioErrorMessage(e));
  } on PixivException catch (e) {
    throw CharacterTagSyncException(e.message);
  } on BlueskyException catch (e) {
    throw CharacterTagSyncException(e.message);
  } on RedditException catch (e) {
    throw CharacterTagSyncException(e.message);
  } on AnthroArtException catch (e) {
    throw CharacterTagSyncException(e.message);
  } on FursuitDbException catch (e) {
    throw CharacterTagSyncException(e.message);
  } on TailspaceException catch (e) {
    throw CharacterTagSyncException(e.message);
  } on FurPicException catch (e) {
    throw CharacterTagSyncException(e.message);
  } on WildDreamException catch (e) {
    throw CharacterTagSyncException(e.message);
  }
  throw const CharacterTagSyncException('Unsupported publication link.');
}

/// Flattens an e621-family post's `tags` category map
/// (`{'general': [...], 'artist': [...], ...}`) into bare tag names,
/// de-duplicated in first-seen order.
List<String> flattenE621PostTags(Map<String, dynamic> post) {
  final Map<String, dynamic>? tags = post['tags'] as Map<String, dynamic>?;
  if (tags == null) return const [];
  final List<String> result = [];
  final Set<String> seen = {};
  for (final Object? value in tags.values) {
    if (value is List) {
      for (final Object? tag in value) {
        final String name = tag.toString();
        if (name.isNotEmpty && seen.add(name)) result.add(name);
      }
    }
  }
  return result;
}

String _dioErrorMessage(DioException e) {
  final int? status = e.response?.statusCode;
  if (status == 404) {
    return 'No post at that link (404). Check the link and try again.';
  }
  if (status == 403 || status == 429) {
    return 'The site blocked this request (bot check, HTTP $status). '
        'Open the post in your browser first, then try again.';
  }
  if (status != null) {
    return 'The site answered with HTTP $status. Try again later.';
  }
  return 'Could not reach the site: ${e.message ?? e.type.name}. '
      'Check your connection and try again.';
}

String _hostName(String host) {
  String name = host.trim().toLowerCase();
  if (name.startsWith('www.')) {
    name = name.substring(4);
  }
  return name;
}

const Set<String> _e621Hosts = {'e621.net', 'e926.net', 'blep.art'};

/// A generic browser user agent for the public fetches: the tag sync
/// reads public pages, and Derpibooru's Anubis wall denies the app's
/// own agent on HTML pages outright.
const String _browserUserAgent =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
