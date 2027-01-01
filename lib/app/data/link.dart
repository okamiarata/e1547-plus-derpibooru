import 'dart:io';

import 'package:e1547/identity/data/data.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/reply/reply.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/topic/topic.dart';
import 'package:e1547/user/user.dart';
import 'package:e1547/wiki/wiki.dart';
import 'package:flutter/material.dart';
import 'package:flutter_custom_tabs/flutter_custom_tabs.dart' as tabs;
import 'package:path_to_regexp/path_to_regexp.dart';
import 'package:url_launcher/url_launcher.dart' as urls;

Future<void> launch(String url) async {
  // External opens never go to an embed URL: YouTube/Vimeo
  // embeds opened directly fail (YouTube Error 153); the
  // canonical watch page is what the browser/app can play.
  Uri uri = Uri.parse(canonicalExternalVideoUrl(url));
  if ((Platform.isAndroid || Platform.isIOS) &&
      ['e621.net', 'e926.net'].contains(uri.host)) {
    await tabs.launchUrl(
      uri,
      customTabsOptions: const tabs.CustomTabsOptions(
        browser: tabs.CustomTabsBrowserConfiguration(
          prefersDefaultBrowser: true,
        ),
      ),
    );
  } else {
    await urls.launchUrl(uri, mode: urls.LaunchMode.externalApplication);
  }
}

const String queryDivider = r'[^\s/?&#]';
const String _showEnding = r':_(s|/show)';

enum LinkType { post, pool, user, wiki, topic, reply }

class Link {
  const Link({required this.type, this.id, this.query, this.host});

  final LinkType type;
  final Object? id;
  final Map<String, String>? query;

  /// The origin host of a cross-source link (`https://x.com` for a
  /// Twitter link). Navigation only resolves it in-app when the
  /// current identity is on that host; on another source the link
  /// opens in the browser instead (the detail page loads through
  /// the current identity's clients, so it would fail there).
  final String? host;
}

@immutable
// ignore: one_member_abstracts
abstract class LinkParser {
  const LinkParser();

  Link? parse(String link);
}

class LeafLinkParser extends LinkParser {
  const LeafLinkParser({required this.path, required this.transformer});

  final String path;
  final Link? Function(Map<String, String> args, Map<String, String>? query)
  transformer;

  @override
  Link? parse(String link) {
    Uri? uri = Uri.tryParse(link);
    if (uri == null) return null;

    String path = uri.path;
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    List<String> names = [];
    Match? match = pathToRegExp(
      this.path,
      parameters: names,
      caseSensitive: false,
    ).firstMatch(path);

    if (match != null) {
      Map<String, String> arguments = extract(names, match);
      Map<String, String>? query = uri.queryParameters;
      if (query.isEmpty) query = null;
      return transformer(arguments, query);
    }

    return null;
  }
}

abstract class BranchLinkParser extends LinkParser {
  const BranchLinkParser();

  List<LinkParser> get parsers;

  @override
  Link? parse(String link) {
    for (LinkParser parser in parsers) {
      Link? result = parser.parse(link);
      if (result != null) {
        return result;
      }
    }
    return null;
  }
}

class E621LinkParser extends BranchLinkParser {
  const E621LinkParser();

  @override
  List<LinkParser> get parsers => [
    LeafLinkParser(
      path:
          r'/post'
          '$_showEnding'
          r'/:id(\d+)',
      transformer: (args, query) =>
          Link(type: LinkType.post, id: int.parse(args['id']!), query: query),
    ),
    LeafLinkParser(
      path: r'/post/:action(view|flag)/:id(\d+)',
      transformer: (args, query) =>
          Link(type: LinkType.post, id: int.parse(args['id']!), query: query),
    ),
    LeafLinkParser(
      path: r'/post/:action(show|view)/:id(\d+)/:title',
      transformer: (args, query) =>
          Link(type: LinkType.post, id: int.parse(args['id']!), query: query),
    ),
    LeafLinkParser(
      path: r'/posts',
      transformer: (args, query) => Link(type: LinkType.post, query: query),
    ),
    LeafLinkParser(
      path: r'/post',
      transformer: (args, query) => Link(type: LinkType.post, query: query),
    ),
    LeafLinkParser(
      path:
          r'/pool'
          '$_showEnding'
          r'/:id(\d+)',
      transformer: (args, query) =>
          Link(type: LinkType.pool, id: int.parse(args['id']!), query: query),
    ),
    LeafLinkParser(
      path: r'/pools',
      transformer: (args, query) => Link(type: LinkType.pool, query: query),
    ),
    LeafLinkParser(
      path: r'/pool',
      transformer: (args, query) => Link(type: LinkType.pool, query: query),
    ),
    LeafLinkParser(
      path:
          r'/user'
          '$_showEnding'
          r'/:name',
      transformer: (args, query) => Link(
        type: LinkType.user,
        id: int.tryParse(args['name']!) ?? args['name']!,
        query: query,
      ),
    ),
    LeafLinkParser(
      path: r'/user',
      transformer: (args, query) => Link(type: LinkType.user, query: query),
    ),
    LeafLinkParser(
      path: r'/wiki_pages/show_or_new',
      transformer: (args, query) =>
          Link(type: LinkType.wiki, id: query?['title'], query: query),
    ),
    LeafLinkParser(
      path: r'/wiki_pages/search',
      transformer: (args, query) => Link(type: LinkType.wiki, query: query),
    ),
    LeafLinkParser(
      path:
          r'/wiki_pages'
          r'/:name',
      transformer: (args, query) => Link(
        type: LinkType.wiki,
        id: int.tryParse(args['name']!) ?? args['name']!,
      ),
    ),
    LeafLinkParser(
      path: r'/wiki_pages',
      transformer: (args, query) => Link(type: LinkType.wiki, query: query),
    ),
    LeafLinkParser(
      path: r'/forum_topics/:id(\d+)',
      transformer: (args, query) =>
          Link(type: LinkType.topic, id: int.parse(args['id']!), query: query),
    ),
    LeafLinkParser(
      path: r'/forum_topics',
      transformer: (args, query) => Link(type: LinkType.topic, query: query),
    ),
    LeafLinkParser(
      path: r'/forum_posts/:id(\d+)',
      transformer: (args, query) =>
          Link(type: LinkType.reply, id: int.parse(args['id']!)),
    ),
    LeafLinkParser(
      path: r'/forum_posts',
      transformer: (args, query) => Link(type: LinkType.reply, query: query),
    ),
    // Twitter / X links (x.com, twitter.com, fxtwitter.com and
    // friends): a status resolves to the tweet, a profile to the
    // user. Host-aware: the parser only matches Twitter hosts (see
    // [parseTwitterLink]), and [Link.host] marks the link so
    // navigation only resolves it on a Twitter identity.
    const TwitterLinkParser(),
    const BlueskyLinkParser(),
    const PixivLinkParser(),
    const RedditLinkParser(),
    const AnthroArtLinkParser(),
    const InkbunnyLinkParser(),
    const WeasylLinkParser(),
    const ItakuLinkParser(),
    const KomgaLinkParser(),
    const MangaDexLinkParser(),
    const Rule34LinkParser(),
    const EhentaiLinkParser(),
    const FursuitDbLinkParser(),
    const TailspaceLinkParser(),
    const FurPicLinkParser(),
    const CustomHostLinkParser(),
    const WildDreamLinkParser(),
    const SoFurryLinkParser(),
    const DeviantArtLinkParser(),
    const FurAffinityLinkParser(),
    const PhilomenaLinkParser(),
    const YerfLinkParser(),
    const YerfVclLinkParser(),
    const PawchiveLinkParser(),
    const ToonkotsuLinkParser(),
    const BoothLinkParser(),
    const ItchLinkParser(),
  ];

  /// Host-aware parsers run first; the e621 leaf paths below
  /// only match danbooru-family hosts (or relative links), so
  /// a `/posts` path on another source never resolves as e621.
  @override
  Link? parse(String link) {
    final Uri? uri = Uri.tryParse(link.trim());
    final String host = uri?.host.toLowerCase() ?? '';
    final bool danbooruFamily =
        host.isEmpty ||
        host == 'e621.net' ||
        host == 'e926.net' ||
        host == 'blep.art';
    for (final LinkParser parser in parsers) {
      final bool isLeaf = parser is LeafLinkParser;
      if (isLeaf && !danbooruFamily) continue;
      final Link? result = parser.parse(link);
      if (result != null) {
        if (isLeaf && host.isNotEmpty) {
          return Link(
            type: result.type,
            id: result.id,
            query: result.query,
            host: 'https://$host',
          );
        }
        return result;
      }
    }
    return null;
  }
}

/// Twitter / X links, parsed with [parseTwitterLink] (hosts
/// x.com, twitter.com, fxtwitter.com, vxtwitter.com, fixupx.com;
/// `/<user>/status/<id>`, `/i/status/<id>`, `/<user>`).
class TwitterLinkParser extends LinkParser {
  const TwitterLinkParser();

  @override
  Link? parse(String link) {
    final TwitterLink? parsed = parseTwitterLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'status' when parsed.statusId != null => Link(
        type: LinkType.post,
        id: parsed.statusId,
        host: 'https://x.com',
      ),
      'profile' when parsed.handle != null => Link(
        type: LinkType.user,
        id: parsed.handle,
        host: 'https://x.com',
      ),
      _ => null,
    };
  }
}

/// Bluesky links (`bsky.app/profile/<handle>/post/<rkey>` and
/// `/profile/<handle>`): a post resolves to the post (registering
/// its ref so the detail fetch can resolve handle -> DID), a
/// profile to the user. Host-aware like Twitter.
class BlueskyLinkParser extends LinkParser {
  const BlueskyLinkParser();

  @override
  Link? parse(String link) {
    final BlueskyLink? parsed = parseBlueskyLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'post' when parsed.handle != null && parsed.rkey != null => Link(
        type: LinkType.post,
        id: registerBlueskyPostRef(
          BlueskyPostRef(handle: parsed.handle, rkey: parsed.rkey),
        ),
        host: 'https://bsky.app',
      ),
      'profile' when parsed.handle != null => Link(
        type: LinkType.user,
        id: parsed.handle,
        host: 'https://bsky.app',
      ),
      _ => null,
    };
  }
}

/// Pixiv links (`pixiv.net/artworks/<id>`, `/users/<id>`,
/// `/novel/show.php?id=<id>`, with optional locale prefix):
/// artwork/novel to post, user to profile.
/// Host-aware like Twitter/Bluesky.
class PixivLinkParser extends LinkParser {
  const PixivLinkParser();

  @override
  Link? parse(String link) {
    final PixivLink? parsed = parsePixivLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'artwork' => Link(
        type: LinkType.post,
        id: parsed.id,
        host: 'https://www.pixiv.net',
      ),
      'novel' => Link(
        type: LinkType.post,
        id: pixivNovelPostId(parsed.id),
        host: 'https://www.pixiv.net',
      ),
      'user' => Link(
        type: LinkType.user,
        id: parsed.id,
        host: 'https://www.pixiv.net',
      ),
      'bookmarks' => Link(
        type: LinkType.post,
        query: {'tags': 'fav:${parsed.id}'},
        host: 'https://www.pixiv.net',
      ),
      'novel-bookmarks' => Link(
        type: LinkType.post,
        query: {'tags': 'fav:${parsed.id} type:reading'},
        host: 'https://www.pixiv.net',
      ),
      'collection' => Link(
        type: LinkType.pool,
        id: parsed.url,
        host: 'https://www.pixiv.net',
      ),
      // Bare /collections (or /collection): the Collections
      // index opens the Pools page, not a single pool.
      'collections-index' => Link(
        type: LinkType.pool,
        id: parsed.url,
        host: 'https://www.pixiv.net',
      ),
      'popular-r18' => const Link(
        type: LinkType.post,
        query: {'tags': 'order:rank pixiv:popular-r18'},
        host: 'https://www.pixiv.net',
      ),
      'user-artworks' => Link(
        type: LinkType.post,
        query: {'tags': 'user:${parsed.id}'},
        host: 'https://www.pixiv.net',
      ),
      'user-illustrations' => Link(
        type: LinkType.post,
        query: {'tags': 'user:${parsed.id} type:image'},
        host: 'https://www.pixiv.net',
      ),
      'user-manga' => Link(
        type: LinkType.post,
        query: {'tags': 'user:${parsed.id} type:manga'},
        host: 'https://www.pixiv.net',
      ),
      'user-novels' => Link(
        type: LinkType.post,
        query: {'tags': 'user:${parsed.id} type:reading'},
        host: 'https://www.pixiv.net',
      ),
      'newest-by-users' => const Link(
        type: LinkType.post,
        query: {'tags': 'pixiv:newest-by-users'},
        host: 'https://www.pixiv.net',
      ),
      'newest-followed' => const Link(
        type: LinkType.post,
        query: {'tags': 'pixiv:newest-followed'},
        host: 'https://www.pixiv.net',
      ),
      _ => null,
    };
  }
}

class RedditLinkParser extends LinkParser {
  const RedditLinkParser();

  @override
  Link? parse(String link) {
    final RedditLink? parsed = parseRedditLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'post' when parsed.numericPostId != null => Link(
        type: LinkType.post,
        id: parsed.numericPostId,
        host: 'https://www.reddit.com',
      ),
      'user' when parsed.username != null => Link(
        type: LinkType.user,
        id: parsed.username,
        host: 'https://www.reddit.com',
      ),
      _ => null,
    };
  }
}

/// anthro.art links (`anthro.art/p/<id>/`, `/<username>/`,
/// `/<username>/gallery/`): a post resolves to the post, a user
/// to the profile. Host-aware like Twitter/Reddit.
class AnthroArtLinkParser extends LinkParser {
  const AnthroArtLinkParser();

  @override
  Link? parse(String link) {
    final AnthroArtLink? parsed = parseAnthroArtLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'post' when parsed.postId != null => Link(
        type: LinkType.post,
        id: parsed.postId,
        host: 'https://anthro.art',
      ),
      'user' when parsed.username != null => Link(
        type: LinkType.user,
        id: parsed.username,
        host: 'https://anthro.art',
      ),
      _ => null,
    };
  }
}

/// Inkbunny links (`/s/<id>`, `/<username>`, pool/search/
/// favorites): host-aware like anthro.art.
class InkbunnyLinkParser extends LinkParser {
  const InkbunnyLinkParser();

  @override
  Link? parse(String link) {
    final InkbunnyLink? parsed = parseInkbunnyLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'post' when parsed.postId != null => Link(
        type: LinkType.post,
        id: parsed.postId,
        host: 'https://inkbunny.net',
      ),
      'user' when parsed.username != null => Link(
        type: LinkType.user,
        id: parsed.username,
        host: 'https://inkbunny.net',
      ),
      'pool' when parsed.poolId != null => Link(
        type: LinkType.pool,
        id: parsed.poolId,
        host: 'https://inkbunny.net',
      ),
      'search' => Link(
        type: LinkType.post,
        query: {'tags': parsed.searchText ?? ''},
        host: 'https://inkbunny.net',
      ),
      'favorites' when parsed.favsUserId != null => Link(
        type: LinkType.post,
        query: {'tags': 'fav:${parsed.favsUserId}'},
        host: 'https://inkbunny.net',
      ),
      _ => null,
    };
  }
}

/// Weasyl links (`/submission/<id>/<slug>`, `/~<login>`):
/// host-aware like Inkbunny.
class WeasylLinkParser extends LinkParser {
  const WeasylLinkParser();

  @override
  Link? parse(String link) {
    final WeasylLink? parsed = parseWeasylLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'post' when parsed.postId != null => Link(
        type: LinkType.post,
        id: parsed.postId,
        host: 'https://www.weasyl.com',
      ),
      'user' when parsed.username != null => Link(
        type: LinkType.user,
        id: parsed.username,
        host: 'https://www.weasyl.com',
      ),
      'search' => Link(
        type: LinkType.post,
        query: {'tags': parsed.username ?? ''},
        host: 'https://www.weasyl.com',
      ),
      _ => null,
    };
  }
}

/// Itaku links (`/images/<id>`, `/posts/<id>`,
/// `/profile/<user>`, `/home/images?tags=`): host-aware.
class ItakuLinkParser extends LinkParser {
  const ItakuLinkParser();

  @override
  Link? parse(String link) {
    final ItakuLink? parsed = parseItakuLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'image' when parsed.postId != null => Link(
        type: LinkType.post,
        id: parsed.postId,
        host: 'https://itaku.ee',
      ),
      'post' when parsed.postId != null => Link(
        type: LinkType.post,
        id: -parsed.postId!,
        host: 'https://itaku.ee',
      ),
      'user' when parsed.username != null => Link(
        type: LinkType.user,
        id: parsed.username,
        host: 'https://itaku.ee',
      ),
      'search' => Link(
        type: LinkType.post,
        query: {'tags': parsed.username ?? ''},
        host: 'https://itaku.ee',
      ),
      _ => null,
    };
  }
}

/// Komga web UI links on a registered self-hosted server
/// (§289): book opens the post, series/collection/read
/// list open the pool.
class KomgaLinkParser extends LinkParser {
  const KomgaLinkParser();

  @override
  Link? parse(String link) {
    final KomgaRef? ref = parseKomgaLink(link);
    if (ref == null) return null;
    return switch (ref.kind) {
      'book' => Link(
        type: LinkType.post,
        id: komgaBookPostId(ref.base, ref.id),
        host: ref.base,
      ),
      'series' => Link(
        type: LinkType.pool,
        id: komgaSeriesPoolId(ref.base, ref.id),
        host: ref.base,
      ),
      'collection' => Link(
        type: LinkType.pool,
        id: komgaCollectionPoolId(ref.base, ref.id),
        host: ref.base,
      ),
      'readlist' => Link(
        type: LinkType.pool,
        id: komgaReadListPoolId(ref.base, ref.id),
        host: ref.base,
      ),
      _ => null,
    };
  }
}

/// MangaDex links (§661): manga opens the post (its pool
/// holds the chapters), chapter opens the chapter post.
class MangaDexLinkParser extends LinkParser {
  const MangaDexLinkParser();

  @override
  Link? parse(String link) {
    final MangaDexLink? parsed = parseMangaDexLink(link);
    if (parsed == null) return null;
    if (parsed.kind == 'manga') {
      registerMangaDexRef(
        mangaDexMangaPostId(parsed.id),
        MangaDexRef(kind: 'manga', id: parsed.id, mangaId: parsed.id),
      );
      return Link(
        type: LinkType.post,
        id: mangaDexMangaPostId(parsed.id),
        host: mangaDexHost,
      );
    }
    registerMangaDexRef(
      mangaDexChapterPostId(parsed.id),
      MangaDexRef(kind: 'chapter', id: parsed.id, chapterId: parsed.id),
    );
    return Link(
      type: LinkType.post,
      id: mangaDexChapterPostId(parsed.id),
      host: mangaDexHost,
    );
  }
}

/// Rule34 links (`index.php?page=post&s=view&id=` / `s=list`).
class Rule34LinkParser extends LinkParser {
  const Rule34LinkParser();

  @override
  Link? parse(String link) {
    final Rule34Link? parsed = parseRule34Link(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'post' when parsed.postId != null => Link(
        type: LinkType.post,
        id: parsed.postId,
        host: 'https://rule34.xxx',
      ),
      'search' => Link(
        type: LinkType.post,
        query: {'tags': parsed.searchTags ?? ''},
        host: 'https://rule34.xxx',
      ),
      _ => null,
    };
  }
}

/// E-Hentai/ExHentai links (`/g/<gid>/<token>/`,
/// `/s/<hash>/<gid>-<page>`, `/uploader/<name>`, search,
/// popular, watched, favorites). Custom Host only.
class EhentaiLinkParser extends LinkParser {
  const EhentaiLinkParser();

  @override
  Link? parse(String link) {
    final EhentaiLink? parsed = parseEhentaiLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'gallery' when parsed.gid != null => Link(
        type: LinkType.pool,
        id: parsed.gid,
        host: parsed.host,
      ),
      'page' when parsed.gid != null && parsed.page != null => Link(
        type: LinkType.post,
        id: ehentaiPagePostId(parsed.gid!, parsed.page!),
        host: parsed.host,
      ),
      'user' when parsed.username != null => Link(
        type: LinkType.user,
        id: parsed.username,
        host: parsed.host,
      ),
      'search' => Link(
        type: LinkType.post,
        query: {'tags': parsed.searchText ?? ''},
        host: parsed.host,
      ),
      'popular' => Link(
        type: LinkType.post,
        query: const {'tags': 'popular:'},
        host: parsed.host,
      ),
      'watched' => Link(
        type: LinkType.post,
        query: const {'tags': 'watched:'},
        host: parsed.host,
      ),
      'favorites' => Link(
        type: LinkType.post,
        query: const {'tags': 'fav:'},
        host: parsed.host,
      ),
      _ => null,
    };
  }
}

/// WildDream links (`wilddream.net/Art/view/<id>`,
/// `/user/<name>`, the gallery path; mirror host too): a post
/// resolves to the post, a user to the profile. Host-aware
/// like anthro.art.
class WildDreamLinkParser extends LinkParser {
  const WildDreamLinkParser();

  @override
  Link? parse(String link) {
    final WildDreamLink? parsed = parseWildDreamLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'post' when parsed.postId != null => Link(
        type: LinkType.post,
        id: parsed.postId,
        host: 'https://www.wilddream.net',
      ),
      'user' when parsed.username != null => Link(
        type: LinkType.user,
        id: parsed.username,
        host: 'https://www.wilddream.net',
      ),
      _ => null,
    };
  }
}

/// db.fursuit.me links (`?c=viewsuit&id=<n>`,
/// `?c=viewuser&nick=<nick>`): a suit resolves to the post, a
/// user to the profile. Host-aware like anthro.art.
class FursuitDbLinkParser extends LinkParser {
  const FursuitDbLinkParser();

  @override
  Link? parse(String link) {
    final FursuitDbLink? parsed = parseFursuitDbLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'suit' when parsed.suitId != null => Link(
        type: LinkType.post,
        id: parsed.suitId,
        host: 'https://db.fursuit.me',
      ),
      'user' when parsed.username != null => Link(
        type: LinkType.user,
        id: parsed.username,
        host: 'https://db.fursuit.me',
      ),
      _ => null,
    };
  }
}

/// Tailspace links (`/c/<title>`, `/artist/<name>`,
/// `/user/<name>` profile). Custom Host
/// compatibility only; comic URLs carry no numeric id, so the
/// provisional registered id resolves through the post client.
class TailspaceLinkParser extends LinkParser {
  const TailspaceLinkParser();

  @override
  Link? parse(String link) {
    final String? galleryQuery = tailspaceGalleryQueryFromLink(link);
    if (galleryQuery != null) {
      return Link(
        type: LinkType.post,
        query: {'tags': galleryQuery},
        host: 'https://tailspace.com',
      );
    }
    final TailspaceLink? parsed = parseTailspaceLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'comic' => Link(
        type: LinkType.post,
        id: registerTailspaceComicLink(link),
        host: 'https://tailspace.com',
      ),
      'artist' || 'user' when parsed.username != null => Link(
        type: LinkType.user,
        id: parsed.username,
        host: 'https://tailspace.com',
      ),
      'post' when parsed.username != null && parsed.postId != null => Link(
        type: LinkType.post,
        id: () {
          final int synthetic = tailspacePostSyntheticId(parsed.postId!);
          registerTailspacePostUrl(synthetic, parsed.url);
          return synthetic;
        }(),
        host: 'https://tailspace.com',
      ),
      _ => null,
    };
  }
}

/// FurPic picture links (`/pictures/<snowflake>`). Custom
/// Host compatibility only; the snowflake registers so the
/// hashed post id resolves through the post client. Other
/// FurPic paths are not post links and do not parse.
class FurPicLinkParser extends LinkParser {
  const FurPicLinkParser();

  @override
  Link? parse(String link) {
    final FurPicLink? parsed = parseFurPicLink(link);
    if (parsed == null) return null;
    registerFurPicPicture(parsed.snowflake);
    return Link(
      type: LinkType.post,
      id: parsed.postId,
      host: 'https://furpic.net',
    );
  }
}

/// Custom Host gallery links (Artist Alley, FurYCH, YCH.art,
/// Commissions.gg, YCH.Commishes, Commiss.io, VGen, FurForge,
/// FurTrack): detail to post, profile to user, FurTrack index
/// to search. Host-aware: only resolves in-app on its own
/// manually added source.
class CustomHostLinkParser extends LinkParser {
  const CustomHostLinkParser();

  @override
  Link? parse(String link) {
    final CustomHostLink? parsed = parseCustomHostLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'post' => Link(
        type: LinkType.post,
        id: parsed.postId,
        host: parsed.source.baseUrl,
      ),
      'user' when parsed.username != null => Link(
        type: LinkType.user,
        id: parsed.username,
        host: parsed.source.baseUrl,
      ),
      'search' when parsed.searchTags != null => Link(
        type: LinkType.post,
        query: {'tags': parsed.searchTags!},
        host: parsed.source.baseUrl,
      ),
      _ => null,
    };
  }
}

/// SoFurry links (`sofurry.com/s/<id>`, `/u/<handle>`): a
/// submission resolves to the post (registering its ref), a
/// user to the profile. Host-aware like anthro.art.
class SoFurryLinkParser extends LinkParser {
  const SoFurryLinkParser();

  @override
  Link? parse(String link) {
    final SoFurryLink? parsed = parseSoFurryLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'post' when parsed.submissionId != null => Link(
        type: LinkType.post,
        id: registerSoFurryPostRef(
          SoFurryPostRef(submissionId: parsed.submissionId!),
        ),
        host: 'https://sofurry.com',
      ),
      'folder' when parsed.handle != null && parsed.folderId != null => Link(
        type: LinkType.pool,
        id: parsed.url,
        host: 'https://sofurry.com',
      ),
      'user' when parsed.handle != null => Link(
        type: LinkType.user,
        id: parsed.handle,
        host: 'https://sofurry.com',
      ),
      _ => null,
    };
  }
}

/// §1363: a link to a known source opens that source in-app
/// whenever possible (Okami: source-page links open in the
/// app with their source, not the browser), even from another
/// source's page — a FANBOX profile's Pixiv user link opens
/// the Pixiv artist in-app. Switches to a saved identity for
/// the host, or creates the preset guest identity; false when
/// no identity/preset can serve it (browser last resort).
Future<bool> ensureIdentityForSourceLink(
  BuildContext context,
  String link,
) async {
  final Link? parsed = const E621LinkParser().parse(link);
  final String? host = parsed?.host;
  if (parsed == null) return false;
  if (host == null) return true;
  final IdentityClient? identities = context.read<IdentityClient?>();
  if (identities == null) return false;
  bool sameHost(String? a) =>
      a != null &&
      (bareCustomHostName(a) == bareCustomHostName(host) ||
          normalizeHostUrl(a) == normalizeHostUrl(host));
  try {
    if (sameHost(identities.identity.host)) return true;
  } on Object catch (_) {
    return false;
  }
  final List<Identity> all = await identities.page(page: 1, limit: 9999);
  for (final Identity identity in all) {
    if (sameHost(identity.host)) {
      await identities.activate(identity.id);
      await WidgetsBinding.instance.endOfFrame;
      return true;
    }
  }
  final SourcePreset? preset = sourcePresetForHost(host);
  if (preset == null) return false;
  final Identity created = await identities.add(
    IdentityRequest(host: preset.host),
  );
  await identities.activate(created.id);
  await WidgetsBinding.instance.endOfFrame;
  return true;
}

/// §1363: open [link] in-app on its own source; false when it
/// is not a known-source link the app can serve.
Future<bool> openSourceLinkInApp(BuildContext context, String link) async {
  if (const E621LinkParser().parse(link) == null) return false;
  if (!await ensureIdentityForSourceLink(context, link)) return false;
  if (!context.mounted) return true;
  return const E621LinkParser().open(context, link);
}

extension LinkOnTapExtension on LinkParser {
  VoidCallback? parseOnTap(BuildContext context, String link) {
    final Link? result = this.parse(link);
    if (result == null) return null;
    // A cross-source link (a Twitter link, for now) only resolves
    // in-app on its own source: the detail page loads through the
    // current identity's clients, so on another source it would
    // fail — let it open in the browser instead.
    final bool crossSource =
        result.host != null && !_isCurrentHost(context, result.host!);

    VoidCallback navWrapper(WidgetBuilder builder, [bool root = false]) {
      return () async {
        if (crossSource) {
          // §1363: switch to that source's identity first;
          // browser only when no identity/preset can serve it.
          if (!await ensureIdentityForSourceLink(context, link)) {
            await launch(link);
            return;
          }
          if (!context.mounted) return;
        }
        if (root) {
          // Reset to Home first, keeping it beneath the pushed
          // page: popping every route left the target as the
          // only route, where back leaves the app.
          resetNavigatorTo(Navigator.of(context), '/');
        }
        Navigator.of(context).push(MaterialPageRoute(builder: builder));
      };
    }

    switch (result.type) {
      case LinkType.post:
        int? id = result.id as int?;
        if (id != null) {
          return navWrapper((context) => PostLoadingPage(id));
        }
        return navWrapper(
          (context) =>
              PostsPage(params: PostParams(tags: result.query?['tags'])),
        );
      case LinkType.pool:
        if (result.id is String) {
          final FurAffinityFolder? folder = parseFurAffinityFolderUrl(
            result.id! as String,
            title: result.query?['title'],
          );
          if (folder != null) {
            return navWrapper(
              (context) => FurAffinityFolderPoolPage(folder: folder),
            );
          }
          final SoFurryFolderPool? sfFolder = parseSoFurryFolderUrl(
            result.id! as String,
            title: result.query?['title'],
          );
          if (sfFolder != null) {
            return navWrapper(
              (context) => SoFurryFolderPoolPage(folder: sfFolder),
            );
          }
          final PixivLink? pixiv = parsePixivLink(result.id! as String);
          if (pixiv != null && pixiv.kind == 'collection') {
            return navWrapper(
              (context) =>
                  PixivCollectionPoolPage(collectionId: pixiv.collectionId!),
            );
          }
          if (pixiv != null && pixiv.kind == 'collections-index') {
            // Bare /collections: the Pools page is the
            // Collections index for Pixiv hosts.
            return navWrapper((context) => const PoolsPage(), true);
          }
        }
        int? id = result.id as int?;
        if (id != null) {
          return navWrapper((context) => PoolLoadingPage(id));
        }
        return navWrapper(
          (context) => PoolsPage(search: PoolParams.fromQuery(result.query)),
          true,
        );
      case LinkType.user:
        Object? id = result.id;
        if (id is int) {
          return navWrapper((context) => UserLoadingPage(id));
        }
        if (id != null) {
          return navWrapper((context) => UserLoadingPage.name(id.toString()));
        }
        break;
      case LinkType.wiki:
        Object? id = result.id;
        if (id is int) {
          return navWrapper((context) => WikiLoadingPage(id));
        }
        if (id != null) {
          return navWrapper((context) => WikiLoadingPage.title(id.toString()));
        }
        break;
      case LinkType.topic:
        int? id = result.id as int?;
        if (id != null) {
          return navWrapper((context) => TopicLoadingPage(id));
        }
        return navWrapper((context) => TopicsPage(query: result.query), true);
      case LinkType.reply:
        int? id = result.id as int?;
        if (id != null) {
          return navWrapper((context) => ReplyLoadingPage(id));
        }
        return navWrapper((context) => TopicsPage(query: result.query), true);
    }
    return null;
  }

  bool open(BuildContext context, String link) {
    VoidCallback? callback = parseOnTap(context, link);
    if (callback != null) {
      callback();
      return true;
    }
    return false;
  }

  /// Whether the current identity is on [host] (a cross-source
  /// link only resolves in-app on its own source). `false` when
  /// the identity cannot be read — the link then opens in the
  /// browser instead of failing in-app.
  bool _isCurrentHost(BuildContext context, String host) {
    try {
      final IdentityClient? identities = context.read<IdentityClient?>();
      final String? current = identities?.identity.host;
      if (current == null) return false;
      return bareCustomHostName(current) == bareCustomHostName(host) ||
          normalizeHostUrl(current) == normalizeHostUrl(host);
    } on Object catch (_) {
      return false;
    }
  }
}

/// DeviantArt links: deviation to post (canonical URL
/// registered for the cold oEmbed detail), gallery to user.
class DeviantArtLinkParser extends LinkParser {
  const DeviantArtLinkParser();

  @override
  Link? parse(String link) {
    final DeviantArtLink? parsed = parseDeviantArtLink(link);
    if (parsed == null) return null;
    if (parsed.kind == 'deviation' && parsed.deviationId != null) {
      registerDeviantArtCanonicalUrl(parsed.deviationId!, link.trim());
      return Link(
        type: LinkType.post,
        id: parsed.deviationId,
        host: 'https://deviantart.com',
      );
    }
    if (parsed.kind == 'search' && parsed.query != null) {
      return Link(
        type: LinkType.post,
        query: {'tags': parsed.query!},
        host: 'https://deviantart.com',
      );
    }
    if (parsed.username != null) {
      return Link(
        type: LinkType.user,
        id: parsed.username,
        host: 'https://deviantart.com',
      );
    }
    return null;
  }
}

/// FurAffinity links (`/view/<id>/`, `/user/<name>/`,
/// `/gallery/<name>/`).
class FurAffinityLinkParser extends LinkParser {
  const FurAffinityLinkParser();

  @override
  Link? parse(String link) {
    final Uri? uri = Uri.tryParse(link.trim());
    if (uri == null || !isFurAffinityHost(uri.host)) return null;
    final List<String> seg = uri.pathSegments
        .where((e) => e.isNotEmpty)
        .toList();
    if (seg.length >= 2 && seg[0] == 'view') {
      final int? id = int.tryParse(seg[1]);
      if (id != null) {
        return Link(
          type: LinkType.post,
          id: id,
          host: 'https://furaffinity.net',
        );
      }
    }
    final FurAffinityFolder? folder = parseFurAffinityFolderUrl(link.trim());
    if (folder != null) {
      return Link(
        type: LinkType.pool,
        id: folder.url,
        query: {'title': folder.title},
        host: 'https://furaffinity.net',
      );
    }
    if (seg.length >= 2 &&
        (seg[0] == 'user' || seg[0] == 'gallery' || seg[0] == 'favorites')) {
      return Link(
        type: LinkType.user,
        id: seg[1],
        host: 'https://furaffinity.net',
      );
    }
    return null;
  }
}

/// Philomena links (Derpibooru/Tantabus/Furbooru):
/// `/images/<id>`, `/profiles/<name|id>`, `/search?q=`.
class PhilomenaLinkParser extends LinkParser {
  const PhilomenaLinkParser();

  @override
  Link? parse(String link) {
    final Uri? uri = Uri.tryParse(link.trim());
    if (uri == null || !isPhilomenaHost(uri.host)) return null;
    final String host = 'https://${uri.host.toLowerCase()}';
    final List<String> seg = uri.pathSegments
        .where((e) => e.isNotEmpty)
        .toList();
    if (seg.length >= 2 && seg[0] == 'images') {
      final int? id = int.tryParse(seg[1]);
      if (id != null) return Link(type: LinkType.post, id: id, host: host);
    }
    if (seg.length >= 2 && seg[0] == 'profiles') {
      return Link(
        type: LinkType.user,
        id: int.tryParse(seg[1]) ?? seg[1],
        host: host,
      );
    }
    if (seg.isNotEmpty && seg[0] == 'search') {
      final String? q = uri.queryParameters['q'];
      if (q != null && q.isNotEmpty) {
        return Link(type: LinkType.post, query: {'tags': q}, host: host);
      }
    }
    return null;
  }
}

/// Yerf links: work to post (ref registered for the cold
/// detail), gallery to the artist user page.
class YerfLinkParser extends LinkParser {
  const YerfLinkParser();

  @override
  Link? parse(String link) {
    final YerfLink? parsed = parseYerfLink(link);
    if (parsed == null || parsed.slug == null) return null;
    if (parsed.kind == 'work' && parsed.file != null) {
      return Link(
        type: LinkType.post,
        id: registerYerfWorkRef(parsed.slug!, parsed.file!),
        host: 'https://yerf.metafur.org',
      );
    }
    return Link(
      type: LinkType.user,
      id: parsed.slug,
      host: 'https://yerf.metafur.org',
    );
  }
}

/// §678 Yerf VCL links: `/post/<id>` to the Gallery post,
/// a search query to the Gallery search.
class YerfVclLinkParser extends LinkParser {
  const YerfVclLinkParser();

  @override
  Link? parse(String link) {
    final Uri? uri = Uri.tryParse(link.trim());
    if (uri == null || !isYerfVclHost(uri.host)) return null;
    final List<String> seg = uri.pathSegments;
    if (seg.length >= 2 && seg[0] == 'post') {
      final int? id = int.tryParse(seg[1]);
      if (id != null) {
        return Link(type: LinkType.post, id: id, host: 'https://vcl.yerf.org');
      }
    }
    final String? q = uri.queryParameters['q'];
    if (q != null && q.isNotEmpty) {
      return Link(
        type: LinkType.post,
        query: {'tags': q},
        host: 'https://vcl.yerf.org',
      );
    }
    return null;
  }
}

/// §689 Pawchive links: a post URL resolves to the
/// Gallery post (registering its reference for the
/// detail refetch), a creator URL to the creator
/// search, the posts page search to Gallery search.
class PawchiveLinkParser extends LinkParser {
  const PawchiveLinkParser();

  @override
  Link? parse(String link) {
    final Uri? uri = Uri.tryParse(link.trim());
    if (uri == null || !isPawchiveHost(uri.host)) return null;
    final PawchiveRef? ref = pawchiveRefFromUrl(link);
    if (ref != null) {
      pawchiveRegisterRef(ref);
      return Link(
        type: LinkType.post,
        id: ref.appId(),
        host: 'https://pawchive.pw',
      );
    }
    final List<String> seg = uri.pathSegments;
    if (seg.length >= 3 && seg[1] == 'user') {
      return Link(
        type: LinkType.post,
        query: {'tags': 'creator:${seg[0]}:${seg[2]}'},
        host: 'https://pawchive.pw',
      );
    }
    final String? q = uri.queryParameters['q'];
    if (q != null && q.isNotEmpty) {
      return Link(
        type: LinkType.post,
        query: {'tags': q},
        host: 'https://pawchive.pw',
      );
    }
    return null;
  }
}

/// §694 ToonKotsu links: a manga URL opens the manga
/// post (its pool holds the chapters), a read URL the
/// chapter post.
class ToonkotsuLinkParser extends LinkParser {
  const ToonkotsuLinkParser();

  @override
  Link? parse(String link) {
    final ToonkotsuLink? parsed = parseToonkotsuLink(link);
    if (parsed == null) return null;
    if (parsed.kind == 'manga') {
      registerToonkotsuRef(
        toonkotsuMangaPostId(parsed.code),
        ToonkotsuRef(kind: 'manga', code: parsed.code),
      );
      return Link(
        type: LinkType.post,
        id: toonkotsuMangaPostId(parsed.code),
        host: toonkotsuBaseUrl,
      );
    }
    final String key = parsed.readSlug ?? parsed.code;
    registerToonkotsuRef(
      toonkotsuChapterPostId(key),
      ToonkotsuRef(
        kind: 'chapter',
        code: parsed.code,
        readSlug: parsed.readSlug,
        chapterLabel: parsed.chapterNumber == null
            ? null
            : 'Chapter ${parsed.chapterNumber}',
      ),
    );
    return Link(
      type: LinkType.post,
      id: toonkotsuChapterPostId(key),
      host: toonkotsuBaseUrl,
    );
  }
}

/// BOOTH links (`booth.pm/en/items/<id>`, `<shop>.booth.pm`,
/// `/en/search/<keyword>`): an item resolves to the Gallery
/// post, a shop to its user page, a search to the Gallery
/// search. Host-aware like anthro.art.
class BoothLinkParser extends LinkParser {
  const BoothLinkParser();

  @override
  Link? parse(String link) {
    final BoothLink? parsed = parseBoothLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'item' when parsed.itemId != null => Link(
        type: LinkType.post,
        id: parsed.itemId,
        host: 'https://booth.pm',
      ),
      'shop' when parsed.shop != null => Link(
        type: LinkType.user,
        id: parsed.shop,
        host: 'https://booth.pm',
      ),
      'search' when parsed.query != null => Link(
        type: LinkType.post,
        query: {'tags': parsed.query!},
        host: 'https://booth.pm',
      ),
      _ => null,
    };
  }
}

/// itch.io links (§440): a project on a creator subdomain
/// resolves to the Gallery post (ref registered, the game
/// id is not in the URL), a creator to the user page.
class ItchLinkParser extends LinkParser {
  const ItchLinkParser();

  @override
  Link? parse(String link) {
    final ItchLink? parsed = parseItchLink(link);
    if (parsed == null) return null;
    return switch (parsed.kind) {
      'project' when parsed.url != null => Link(
        type: LinkType.post,
        id: registerItchGameRef(parsed.url!),
        host: 'https://itch.io',
      ),
      'creator' when parsed.creator != null => Link(
        type: LinkType.user,
        id: parsed.creator,
        host: 'https://itch.io',
      ),
      _ => null,
    };
  }
}
