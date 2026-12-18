import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/data/tag_sync.dart';

/// The outcome of resolving a publication link to its post.
///
/// - [PublicationLinkUnsupported]: the URL is not a publication on
///   a supported source (a board, a document, another site).
/// - [PublicationLinkResolved]: the post was fetched — ready for a
///   gallery tile and detail page, or for its image URL.
/// - [PublicationLinkFailed]: the URL is a publication link, but
///   the fetch failed.
///
/// This is the one shared link→post helper: the References grid,
/// the template editor's image URL field and the character tag
/// sync's link parsing all go through it (the tag sync predates
/// it and still fetches tags itself — see [syncCharacterTagsFromLink]).
sealed class PublicationLinkResolution {
  const PublicationLinkResolution();
}

class PublicationLinkUnsupported extends PublicationLinkResolution {
  const PublicationLinkUnsupported();
}

class PublicationLinkResolved extends PublicationLinkResolution {
  const PublicationLinkResolved({
    required this.post,
    required this.host,
    required this.kind,
  });

  /// The fetched post, ready for a gallery tile and detail page.
  final Post post;

  /// The host the post lives on (e.g. `derpibooru.org`).
  final String host;

  /// The site kind from [parseCharacterPublicationLink]
  /// (`philomena`, `e621`, `furaffinity` or `twitter`).
  final String kind;
}

class PublicationLinkFailed extends PublicationLinkResolution {
  const PublicationLinkFailed(this.message);

  final String message;
}

/// Fetches the post a publication link points at, reusing the tag
/// sync's link parsing and public fetch pattern: a plain
/// browser-like Dio (no identity attached — the link's host may
/// differ from the active source, and the public post endpoints
/// need no auth). FurAffinity may still demand the stored session
/// cookies, passed as [furAffinityCookie] (see
/// [furAffinitySessionCookie]).
///
/// Supported links (anything else is [PublicationLinkUnsupported]):
/// Philomena `…/images/<id>` → `GET /api/v1/json/images/<id>`;
/// e621 family `…/posts/<id>` → `GET /posts/<id>.json`;
/// FurAffinity `…/view/<id>` → the submission page, parsed with
/// the FA adapter's selectors; Twitter / X `…/status/<id>` → the
/// tweet via the FxTwitter proxy.
Future<PublicationLinkResolution> resolvePublicationLink(
  String link, {
  Dio? dio,
  String? furAffinityCookie,
  String? tailspaceCookie,
}) async {
  final CharacterPublicationLink? parsed = parseCharacterPublicationLink(link);
  if (parsed == null) {
    return const PublicationLinkUnsupported();
  }
  final Dio client = dio ?? _defaultDio();
  try {
    switch (parsed.kind) {
      case 'philomena':
        final Response response = await client.get(
          'https://${parsed.host}/api/v1/json/images/${parsed.id}',
        );
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;
        return PublicationLinkResolved(
          post: PhilomenaPost.fromJson(data['image']),
          host: parsed.host,
          kind: 'philomena',
        );
      case 'e621':
        final Response response = await client.get(
          'https://${parsed.host}/posts/${parsed.id}.json',
          queryParameters: {'v2': true, 'mode': 'extended'},
        );
        return PublicationLinkResolved(
          post: E621Post.fromJson(response.data),
          host: parsed.host,
          kind: 'e621',
        );
      case 'furaffinity':
        final Response response = await client.get(
          'https://${parsed.host}/view/${parsed.id}',
          options: Options(
            responseType: ResponseType.plain,
            // The stored session cookies ride on this request, not
            // on the client: the same Dio may resolve links on
            // other hosts, and the cookies belong to FurAffinity.
            headers: furAffinityCookie == null
                ? null
                : {HttpHeaders.cookieHeader: furAffinityCookie},
          ),
        );
        final Post post = furAffinitySubmissionPage(
          furAffinityParseHtml(response.data as String),
          id: parsed.id,
          baseUrl: 'https://${parsed.host}',
        ).post;
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'furaffinity',
        );
      case 'twitter':
        final Post? post = await fetchTwitterStatusPost(client, parsed.id);
        if (post == null || post.uploaderName == null) {
          return const PublicationLinkFailed(
            'That tweet is unavailable (deleted, protected, or the '
            'FxTwitter proxy could not read it).',
          );
        }
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'twitter',
        );
      case 'bluesky':
        final BlueskyPostView? view = await fetchBlueskyPostByLink(
          client,
          link,
        );
        if (view == null) {
          return const PublicationLinkFailed(
            'That Bluesky post is unavailable (deleted or blocked).',
          );
        }
        return PublicationLinkResolved(
          post: view.post,
          host: parsed.host,
          kind: 'bluesky',
        );
      case 'pixiv':
        final Post? post = await fetchPixivPostByLink(client, link);
        if (post == null) {
          return const PublicationLinkFailed(
            'That Pixiv artwork is unavailable.',
          );
        }
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'pixiv',
        );
      case 'anthroart':
        final Post? post = await fetchAnthroArtPostByLink(client, link);
        if (post == null) {
          return const PublicationLinkFailed(
            'That anthro.art post is unavailable.',
          );
        }
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'anthroart',
        );
      case 'rule34':
        return const PublicationLinkFailed(
          'Rule34 posts need your own API key in the Rule34 '
          '(Kurosearch) source; open the post there instead.',
        );
      case 'inkbunny':
        final Post? post = await fetchInkbunnyPostByLink(client, link);
        if (post == null) {
          return const PublicationLinkFailed(
            'That Inkbunny submission is unavailable.',
          );
        }
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'inkbunny',
        );
      case 'weasyl':
        final Post? post = await fetchWeasylPostByLink(client, link);
        if (post == null) {
          return const PublicationLinkFailed(
            'That Weasyl submission is unavailable.',
          );
        }
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'weasyl',
        );
      case 'itaku':
        final Post? post = await fetchItakuPostByLink(client, link);
        if (post == null) {
          return const PublicationLinkFailed(
            'That Itaku submission is unavailable.',
          );
        }
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'itaku',
        );
      case 'fursuitdb':
        final Post? post = await fetchFursuitDbPostByLink(client, link);
        if (post == null) {
          return const PublicationLinkFailed('That fursuit is unavailable.');
        }
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'fursuitdb',
        );
      case 'tailspace':
        final Post? post = await fetchTailspacePostByLink(
          client,
          link,
          cookie: tailspaceCookie,
        );
        if (post == null) {
          return const PublicationLinkFailed(
            'That Tailspace comic is unavailable.',
          );
        }
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'tailspace',
        );
      case 'furpic':
        final Post? post = await fetchFurPicPostByLink(client, link);
        if (post == null) {
          return const PublicationLinkFailed(
            'That FurPic picture is unavailable.',
          );
        }
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'furpic',
        );
      case 'wilddream':
        final Post? post = await fetchWildDreamPostByLink(client, link);
        if (post == null) {
          return const PublicationLinkFailed(
            'That WildDream post is unavailable.',
          );
        }
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'wilddream',
        );
      case 'sofurry':
        // Writing submissions import the same way: cover,
        // title/body text and tags as a gallery post.
        final Post? post = await fetchSoFurryPostByLink(client, link);
        if (post == null) {
          return const PublicationLinkFailed(
            'That SoFurry submission is unavailable.',
          );
        }
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'sofurry',
        );
      case 'booth':
        final Post? post = await fetchBoothPostByLink(client, link);
        if (post == null) {
          return const PublicationLinkFailed('That BOOTH item is unavailable.');
        }
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'booth',
        );
      case 'deviantart':
        // Guest oEmbed detail, the same read Gallery uses
        // without a session; the detail page then refetches
        // through the saved DeviantArt identity when there
        // is one (client override in Feeds), so signed-in
        // mature content is not stuck with the guest blur.
        final String canonical = deviantArtCanonicalUrl(parsed.id) ?? link;
        final Response response = await client.get(
          '$deviantArtOEmbedBase/oembed',
          queryParameters: {'url': canonical},
        );
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;
        return PublicationLinkResolved(
          post: deviantArtPostFromOEmbed(
            data,
            listPost: null,
            canonicalUrl: canonical,
          ),
          host: parsed.host,
          kind: 'deviantart',
        );
      case 'customhost':
        final Post? post = await fetchCustomHostPostByLink(client, link);
        if (post == null) {
          return const PublicationLinkFailed(
            'That post is unavailable as a guest. It may need '
            'the website session in Gallery.',
          );
        }
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'customhost',
        );
      case 'reddit':
        final Post? post = await fetchRedditPostByLink(client, link);
        if (post == null) {
          return const PublicationLinkFailed(
            'That Reddit post is unavailable.',
          );
        }
        return PublicationLinkResolved(
          post: post,
          host: parsed.host,
          kind: 'reddit',
        );
    }
  } on DioException catch (e) {
    return PublicationLinkFailed(_dioErrorMessage(e));
  } on PixivException catch (e) {
    return PublicationLinkFailed(e.message);
  } on BlueskyException catch (e) {
    return PublicationLinkFailed(e.message);
  } on RedditException catch (e) {
    return PublicationLinkFailed(e.message);
  } on AnthroArtException catch (e) {
    return PublicationLinkFailed(e.message);
  } on FursuitDbException catch (e) {
    return PublicationLinkFailed(e.message);
  } on TailspaceException catch (e) {
    return PublicationLinkFailed(e.message);
  } on FurPicException catch (e) {
    return PublicationLinkFailed(e.message);
  } on BoothException catch (e) {
    return PublicationLinkFailed(e.message);
  } on WildDreamException catch (e) {
    return PublicationLinkFailed(e.message);
  } on SoFurryException catch (e) {
    return PublicationLinkFailed(e.message);
  } on CustomHostException catch (e) {
    return PublicationLinkFailed(e.message);
  } on Object catch (e) {
    return PublicationLinkFailed('Could not read that post: $e');
  }
  return const PublicationLinkFailed('Unsupported publication link.');
}

Dio _defaultDio() => Dio(
  BaseOptions(
    headers: {HttpHeaders.userAgentHeader: _browserUserAgent},
    connectTimeout: const Duration(seconds: 30),
    sendTimeout: const Duration(seconds: 30),
    receiveTimeout: const Duration(seconds: 30),
  ),
);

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

/// A generic browser user agent for the public fetches: the
/// resolution reads public pages, and Derpibooru's Anubis wall
/// denies the app's own agent on HTML pages outright.
const String _browserUserAgent =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

/// The post's mosaic-cover image: the sample (medium)
/// representation, falling back to the preview, then the full
/// file — never the full original when a smaller one exists.
/// `null` when the post has no image (a text-only tweet).
String? publicationPostCoverUrl(Post post) =>
    post.sample ?? post.preview ?? post.file;

/// Resolves publication links to posts, caching each link's
/// resolution in memory by link: a rebuild or a scroll back to
/// the tile reuses the same Future and never re-fetches. Call
/// [invalidate] when a link's target may have changed, so the
/// next resolve fetches again.
class PublicationLinkResolver {
  PublicationLinkResolver({Dio Function()? createDio}) : _createDio = createDio;

  final Dio Function()? _createDio;

  final Map<String, Future<PublicationLinkResolution>> _cache = {};

  Future<PublicationLinkResolution> resolve(
    String link, {
    String? furAffinityCookie,
    String? tailspaceCookie,
  }) {
    return _cache.putIfAbsent(
      link,
      () => resolvePublicationLink(
        link,
        furAffinityCookie: furAffinityCookie,
        tailspaceCookie: tailspaceCookie,
        dio: _createDio?.call(),
      ),
    );
  }

  void invalidate(String link) => _cache.remove(link);

  void clear() => _cache.clear();
}

/// Resolves a pasted template-image URL to the image URL to store:
/// a direct image URL is stored as-is; a publication link resolves
/// to the post's sample (mosaic cover — an HTML post page can never
/// render as an image); anything else throws
/// [TemplateImageUrlException] with a dialog-ready message.
Future<String> templateImageUrlForPaste(
  String url, {
  Dio? dio,
  String? furAffinityCookie,
}) async {
  final String trimmed = url.trim();
  if (isDirectImageUrl(trimmed)) return trimmed;
  final PublicationLinkResolution result = await resolvePublicationLink(
    trimmed,
    dio: dio,
    furAffinityCookie: furAffinityCookie,
  );
  return switch (result) {
    PublicationLinkResolved(:final post) =>
      publicationPostCoverUrl(post) ??
          (throw const TemplateImageUrlException(
            'That post has no image to use as a cover.',
          )),
    PublicationLinkFailed(:final message) => throw TemplateImageUrlException(
      message,
    ),
    PublicationLinkUnsupported() => throw const TemplateImageUrlException(
      'That is not an image link or a post link. Paste a direct '
      'image URL, or the link of a post on Derpibooru, e621, '
      'FurAffinity, Twitter, Bluesky, Pixiv, Reddit, anthro.art, '
      'Inkbunny, Itaku, Weasyl, '
      'db.fursuit.me or WildDream.',
    ),
  };
}

/// A pasted template-image URL that cannot be stored (not a direct
/// image URL, not a resolvable publication link, or the fetch
/// failed) — [message] is shown in the dialog as-is.
class TemplateImageUrlException implements Exception {
  const TemplateImageUrlException(this.message);

  final String message;

  @override
  String toString() => message;
}
