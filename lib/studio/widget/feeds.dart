import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Icon for a feed item kind: what "multimedia" looks like in
/// the list. Articles get a text icon, videos a play icon,
/// audio/podcasts a music icon.
IconData feedItemKindIcon(FeedItemKind kind) => switch (kind) {
  FeedItemKind.article => Icons.article,
  FeedItemKind.video => Icons.play_circle_outline,
  FeedItemKind.audio => Icons.music_note,
};

/// Saved Pixiv-family headers for FANBOX (Okami 2026-12-11:
/// FANBOX signs in with Pixiv; only FANBOXSESSID travels to
/// fanbox.cc, filtered in the data layer).
Future<Map<String, String>?> fanboxSessionHeaders(BuildContext context) async {
  try {
    // §137: merge every family identity's jar (FANBOX
    // identity wins for its own cookie) instead of picking
    // one row — a stale/guest cookie on the picked row, or
    // the good cookie living only on another row, read as
    // "need a sign-in" after reconnecting.
    return mergedFanboxSessionHeaders([
      for (final Identity e in await context.read<IdentityClient>().all())
        (host: e.host, headers: e.headers),
    ]);
  } on Object catch (_) {
    return null;
  }
}

/// Opens the FANBOX website-session capture itself (its
/// own link, Okami 2026-12-11) for the saved Pixiv-family
/// identity; with none saved, the Pixiv identity page.
Future<void> reconnectFanboxSession(BuildContext context) async {
  final NavigatorState navigator = Navigator.of(context);
  final List<Identity> identities = await context.read<IdentityClient>().all();
  Identity? target;
  for (final Identity e in identities) {
    if ((isPixivHost(e.host) || isBoothHost(e.host) || isFanboxHost(e.host)) &&
        e.username != null) {
      target = e;
      break;
    }
  }
  if (!context.mounted) return;
  if (target == null) {
    await navigator.push(
      MaterialPageRoute(
        builder: (context) =>
            const IdentityPage(initialHost: 'https://www.pixiv.net'),
      ),
    );
    return;
  }
  final Identity shown = target;
  await navigator.push(
    MaterialPageRoute(
      builder: (context) => philomenaDesktopWebView
          ? PixivDesktopSessionCapturePage(identity: shown, service: 'fanbox')
          : pixivWebSessionCapturePage(context, shown, service: 'fanbox'),
    ),
  );
}

/// FANBOX write failure with its way out attached (§312):
/// a session failure offers Sign in straight into the
/// FANBOX capture, never just text telling Okami to go
/// find Edit account after he already connected it there.
void showFanboxWriteError(BuildContext context, Object error) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('$error'),
      duration: const Duration(seconds: 8),
      action: error is FanboxSessionException
          ? SnackBarAction(
              label: context.tr('Sign in'),
              onPressed: () => unawaited(reconnectFanboxSession(context)),
            )
          : null,
    ),
  );
}

/// Tappable FANBOX creator row (§313, phone 2026-12-13):
/// real profile image + display name at Gallery-creator
/// size (never only a small @handle in the subtitle),
/// whole row opens the in-app creator profile with its
/// Posts/Plan/Shop and real Follow. Initial-letter avatar
/// only when FANBOX served no icon.
class FanboxCreatorRow extends StatelessWidget {
  const FanboxCreatorRow({super.key, required this.item, this.onTap});

  final FeedItem item;

  /// Test seam / host override; production pushes
  /// [FanboxCreatorPage].
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final String? creatorId = fanboxCreatorIdFromItem(item);
    if (creatorId == null) return const SizedBox.shrink();
    final String name = (item.authorName ?? '').trim().isEmpty
        ? '@$creatorId'
        : item.authorName!.trim();
    final String? avatar = item.authorAvatarUrl;
    final ThemeData theme = Theme.of(context);
    return Semantics(
      button: true,
      label: 'Open FANBOX creator $name (@$creatorId)',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap:
            onTap ??
            () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => FanboxCreatorPage(creatorId: creatorId),
              ),
            ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundImage: avatar == null || avatar.isEmpty
                    ? null
                    : NetworkImage(avatar),
                onBackgroundImageError: avatar == null || avatar.isEmpty
                    ? null
                    : (_, _) {},
                child: avatar == null || avatar.isEmpty
                    ? Text(name.replaceFirst('@', '').characters.first)
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'pixivFANBOX @$creatorId',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the Pixiv website-session capture itself for the
/// saved Pixiv identity (feed bot check, phone 2026-12-12:
/// the error button must go straight to capture, not the
/// generic Add source dialog).
Future<void> reconnectPixivSession(BuildContext context) async {
  final NavigatorState navigator = Navigator.of(context);
  final List<Identity> identities = await context.read<IdentityClient>().all();
  Identity? target;
  for (final Identity e in identities) {
    if (isPixivHost(e.host) && e.username != null) {
      target = e;
      break;
    }
  }
  if (!context.mounted) return;
  if (target == null) {
    await navigator.push(
      MaterialPageRoute(
        builder: (context) =>
            const IdentityPage(initialHost: 'https://www.pixiv.net'),
      ),
    );
    return;
  }
  final Identity shown = target;
  await navigator.push(
    MaterialPageRoute(
      builder: (context) => philomenaDesktopWebView
          ? PixivDesktopSessionCapturePage(identity: shown, service: 'pixiv')
          : pixivWebSessionCapturePage(context, shown, service: 'pixiv'),
    ),
  );
}

/// Saved F-List headers for Groups threads: prefer a named
/// identity carrying the website session, like the Feeds
/// subscription load. Only the Cookie header travels, only to
/// f-list.net (filtered in the data layer).
Future<Map<String, String>?> fListSessionHeaders(BuildContext context) async {
  try {
    Identity? identity;
    for (final Identity e in await context.read<IdentityClient>().all()) {
      if (!isFListHost(e.host)) continue;
      if (identity == null ||
          (hasFListSession(e.headers) && !hasFListSession(identity.headers)) ||
          (hasFListSession(e.headers) == hasFListSession(identity.headers) &&
              identity.username == null &&
              e.username != null)) {
        identity = e;
      }
    }
    return identity?.headers;
  } on Object catch (_) {
    return null;
  }
}

/// Resolves an excerpt feed item to its full interpreted
/// body. An F-List Groups thread card only knows its title
/// until opened: it resolves through the shared Groups
/// parser with the saved session (all posts, pagination
/// included), never the placeholder text and never a bare
/// WebView of thread.php. Other excerpts use the generic
/// article extraction.
Future<FeedItem> resolveFeedItemForReader(
  BuildContext context,
  FeedItem item,
) async {
  final String? threadId = parseFListThreadId(item.link);
  if (threadId != null) {
    final Dio dio = Dio();
    try {
      final FeedItem full = await fetchFListThreadFeedItem(
        dio,
        threadId,
        headers: context.mounted ? await fListSessionHeaders(context) : null,
        feedTitle: item.feedTitle,
        feedUrl: item.feedUrl,
      );
      return full.copyWith(
        summary: item.summary ?? full.summary,
        tags: item.tags.isEmpty ? full.tags : item.tags,
        nsfw: item.nsfw || full.nsfw,
      );
    } finally {
      dio.close();
    }
  }
  return FeedClient().fetchFullArticle(item);
}

/// §564/§565: a Gallery-source feed card is a list stub by
/// construction — FurAffinity carries no content at all,
/// SoFurry only image + byline + title, tag subscriptions
/// only a cover — so exporting the card exported the image
/// without the rest (SoFurry/FA, phone 2026-12-16) while
/// Gallery exported the complete post. Such a stub resolves
/// its full post detail before Share/Export, exactly like
/// FANBOX (§539) and excerpt articles (§560). A real article
/// that merely links a post keeps its own body: only virtual
/// Gallery feeds, tag-subscription origins and content-less
/// publication cards count as stubs. Rule34 never resolves
/// here (only Kurosearch, in its own source).
bool galleryFeedItemNeedsPostResolution(FeedItem item) {
  final CharacterPublicationLink? parsed = parseCharacterPublicationLink(
    item.link,
  );
  if (parsed == null || parsed.kind == 'rule34') return false;
  final String feedUrl = item.feedUrl.trim().toLowerCase();
  if (feedUrl.startsWith('furaffinity://') ||
      feedUrl.startsWith('sofurry://') ||
      feedUrl.startsWith('tailspace://') ||
      feedUrl.startsWith('deviantart://')) {
    return true;
  }
  final String feedHost =
      Uri.tryParse(
        item.feedUrl,
      )?.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '') ??
      '';
  if (feedHost == parsed.host) return true;
  return !item.hasContent;
}

/// §564/§565: the complete export document of a resolved
/// Gallery post behind a feed stub — same document Gallery
/// Share/Export builds (image, description, artist, tags,
/// sources, metadata), titled by the card when the post
/// description carries no title line.
PostDocument galleryFeedExportDocument(
  FeedItem item,
  Post post, {
  required String host,
}) => postDocument(post, host: host, fallbackTitle: item.title);

/// §564/§565: fetch the full post behind a Gallery feed
/// stub through its exact saved source first (session/API
/// key included — FurAffinity/SoFurry), then the public
/// publication resolver. Null keeps the card export as the
/// honest fallback.
Future<PostDocument?> resolveGalleryFeedExportDocument(
  BuildContext context,
  FeedItem item,
) async {
  if (!galleryFeedItemNeedsPostResolution(item)) return null;
  final CharacterPublicationLink parsed = parseCharacterPublicationLink(
    item.link,
  )!;
  try {
    final Client? exact = await exactSourceClient(context, parsed.host);
    if (!context.mounted) return null;
    if (exact != null) {
      try {
        final Post post = await exact.posts.get(id: parsed.id);
        return galleryFeedExportDocument(item, post, host: parsed.host);
      } on Object {
        // Fall through to the public resolution below.
      }
    }
    if (!context.mounted) return null;
    String? furAffinityCookie;
    String? tailspaceCookie;
    try {
      furAffinityCookie = await furAffinitySessionCookie(context);
    } on Object {
      furAffinityCookie = null;
    }
    try {
      if (context.mounted) {
        tailspaceCookie = await tailspaceSessionCookie(context);
      }
    } on Object {
      tailspaceCookie = null;
    }
    final PublicationLinkResolution resolution = await resolvePublicationLink(
      item.link,
      furAffinityCookie: furAffinityCookie,
      tailspaceCookie: tailspaceCookie,
    );
    if (resolution is PublicationLinkResolved) {
      return galleryFeedExportDocument(
        item,
        resolution.post,
        host: resolution.host,
      );
    }
  } on Object {
    return null;
  }
  return null;
}

/// "Search Creators and tags" (HAR 2026-12-11): returns the
/// picked creator or tag feed URL, or null.
Future<String?> showFanboxSearch(
  BuildContext context, {
  String initialQuery = '',
}) async {
  final Map<String, String>? headers = await fanboxSessionHeaders(context);
  if (!context.mounted) return null;
  final TextEditingController controller = TextEditingController(
    text: initialQuery,
  );
  FanboxSearchResults? results;
  String? error;
  bool errorNeedsSignIn = false;
  bool busy = false;
  // Recognized followed creators + recommended to discover
  // (Okami 2026-12-11): loaded once when the dialog opens.
  List<FanboxCreator> following = const [];
  List<FanboxCreator> recommended = const [];
  final Set<String> followedIds = {};
  final Set<String> unfollowedIds = {};
  bool discoveryStarted = false;
  final String? picked = await showDialog<String>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) {
        Future<void> toggleFollow(FanboxCreator c, bool followed) async {
          try {
            await setFanboxCreatorFollow(
              c,
              follow: !followed,
              headers: headers,
            );
            if (followed) {
              followedIds.remove(c.creatorId);
              unfollowedIds.add(c.creatorId);
            } else {
              followedIds.add(c.creatorId);
              unfollowedIds.remove(c.creatorId);
            }
            if (dialogContext.mounted) setDialogState(() {});
          } on Object catch (e) {
            error = '$e';
            errorNeedsSignIn = e is FanboxSessionException;
            if (dialogContext.mounted) setDialogState(() {});
          }
        }

        Widget creatorTile(FanboxCreator c) {
          final bool followed =
              !unfollowedIds.contains(c.creatorId) &&
              (c.isFollowed || followedIds.contains(c.creatorId));
          return ListTile(
            leading: c.iconUrl == null
                ? const Icon(Icons.person)
                : CircleAvatar(backgroundImage: NetworkImage(c.iconUrl!)),
            title: Text(c.name),
            subtitle: Text(
              '@${c.creatorId}${c.hasAdultContent ? ' · NSFW' : ''}',
            ),
            // §345: no Follow button without a FANBOX session.
            trailing: headers == null
                ? null
                : FilledButton.tonal(
                    onPressed: () => toggleFollow(c, followed),
                    child: Text(followed ? 'Following' : 'Follow'),
                  ),
            // A user opens their full profile (Posts/Plan/Shop,
            // Okami 2026-12-11); its + subscribes and closes both.
            onTap: () {
              final NavigatorState nav = Navigator.of(dialogContext);
              nav.push(
                MaterialPageRoute(
                  builder: (_) => FanboxCreatorPage(
                    creatorId: c.creatorId,
                    onSubscribe: (url, title) async {
                      nav.pop();
                      nav.pop(url);
                    },
                  ),
                ),
              );
            },
          );
        }

        if (!discoveryStarted) {
          discoveryStarted = true;
          () async {
            try {
              following = await fetchFanboxFollowing(headers: headers);
              followedIds.addAll(following.map((c) => c.creatorId));
            } on Object catch (_) {
              // No FANBOX cookie yet: search still works; the
              // Follow action itself explains reconnecting.
            }
            try {
              recommended = await fetchFanboxRecommended(headers: headers);
            } on Object catch (_) {}
            if (dialogContext.mounted) setDialogState(() {});
          }();
        }

        Future<void> run() async {
          setDialogState(() {
            busy = true;
            error = null;
            errorNeedsSignIn = false;
          });
          try {
            results = await searchFanbox(controller.text, headers: headers);
          } on Object catch (e) {
            error = '$e';
          }
          if (dialogContext.mounted) setDialogState(() => busy = false);
        }

        return AlertDialog(
          title: Text(context.tr('Search Creators and tags')),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: controller,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Creator or tag',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onSubmitted: (_) => run(),
                ),
                if (busy) const LinearProgressIndicator(),
                if (error != null) ...[
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(dialogContext).colorScheme.error,
                    ),
                  ),
                  if (errorNeedsSignIn)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.icon(
                        onPressed: () async {
                          Navigator.of(dialogContext).pop();
                          await reconnectFanboxSession(context);
                        },
                        icon: const Icon(Icons.login),
                        label: Text(context.tr('Sign in')),
                      ),
                    ),
                ],
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      if (results != null) ...[
                        for (final FanboxCreator c in results!.creators)
                          creatorTile(c),
                        for (final ({String tag, int count}) t in results!.tags)
                          ListTile(
                            leading: const Icon(Icons.tag),
                            title: Text('#${t.tag}'),
                            subtitle: Text('${t.count} posts'),
                            onTap: () => Navigator.of(
                              dialogContext,
                            ).pop(fanboxTagFeedUrl(t.tag)),
                          ),
                        if (results!.creators.isEmpty && results!.tags.isEmpty)
                          ListTile(
                            title: Text(
                              context.tr('No creators or tags found'),
                            ),
                          ),
                      ] else ...[
                        if (following.isNotEmpty) ...[
                          ListTile(
                            title: Text(context.tr('Following on FANBOX')),
                          ),
                          for (final FanboxCreator c in following)
                            creatorTile(c),
                        ],
                        if (recommended.isNotEmpty) ...[
                          ListTile(title: Text(context.tr('Recommended'))),
                          for (final FanboxCreator c in recommended)
                            if (!followedIds.contains(c.creatorId))
                              creatorTile(c),
                        ],
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: busy ? null : run,
              child: Text(context.tr('Search')),
            ),
          ],
        );
      },
    ),
  );
  controller.dispose();
  return picked;
}

/// FANBOX home (Okami 2026-12-11; order §315 2026-12-13):
/// search bar on top and four sections in this exact order —
/// New (the followed home's newest posts, the default tab so
/// the feed loads first instead of sitting on Loading
/// follows), Recommended users, Subscribed (local FluffyHoofs
/// subscriptions, their own section — never mixed into
/// Follows, phone 2026-12-12) and Follows (real account
/// follows, with Manage follows). Wide layouts show the
/// columns side by side in the same order; narrow ones tab
/// between them, New first. Every user opens their full
/// profile ([FanboxCreatorPage]: Posts/Plan/Shop).
class FanboxHomeBody extends StatefulWidget {
  const FanboxHomeBody({
    super.key,
    this.onSubscribe,
    this.readerContentBuilder,
    this.loadSubscribedCreators,
  });
  final Future<void> Function(String url, String title)? onSubscribe;

  /// Creators subscribed locally in FluffyHoofs (the normal
  /// Feeds subscriptions): they get their own Subscribed
  /// section here, never mixed into the account Follows
  /// (phone 2026-12-12).
  final Future<List<FanboxCreator>> Function()? loadSubscribedCreators;
  final Widget Function(BuildContext context, FeedItem item)?
  readerContentBuilder;
  @override
  State<FanboxHomeBody> createState() => FanboxHomeBodyState();
}

class FanboxHomeBodyState extends State<FanboxHomeBody> {
  final TextEditingController _searchController = TextEditingController();
  List<FanboxCreator> _following = const [];
  List<FanboxCreator> _subscribed = const [];
  List<FanboxCreator> _recommended = const [];
  List<FeedItem> _newPosts = const [];
  String? _followingError;
  String? _recommendedError;
  String? _newError;
  String? _searchError;
  FanboxSearchResults? _results;
  List<FeedItem>? _postResults;
  bool _searchPosts = false;
  bool _postScopeGeneral = true;
  bool _loadingNew = true;
  bool _loadingRecommended = true;
  bool _loadingSubscribed = true;
  bool _loadingFollows = true;
  bool get _loading => _loadingNew || _loadingRecommended || _loadingFollows;
  bool _searching = false;
  // §345: follow surfaces only with a FANBOX session.
  bool _hasFanboxSession = false;
  int _searchGeneration = 0;
  final Set<String> _followedIds = {};
  final Set<String> _unfollowedIds = {};
  final Set<String> _subscribedIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => refresh());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// §315: New loads first (the default tab) so the feed
  /// paints without waiting on Follows; Recommended (guest)
  /// starts alongside, local Subscribed paints from disk,
  /// and Follows loads after New — only the New fallback
  /// (followed creators' own feeds, §304) pulls Follows in
  /// earlier, when post.listHome itself was rejected. Each
  /// section paints as it lands; a failure stays in its own
  /// section, never hiding the others.
  Future<void> refresh() async {
    if (mounted) {
      setState(() {
        _loadingNew = true;
        _loadingRecommended = true;
        _loadingSubscribed = true;
        _loadingFollows = true;
      });
    }
    final Map<String, String>? headers = await fanboxSessionHeaders(context);
    _hasFanboxSession = headers != null;
    // Local subscriptions paint first, in their own
    // Subscribed section: subscribing in the app must show
    // here even while the FANBOX-account follows cannot
    // load (no FANBOX cookie), but they are not follows
    // and never stand in for them (phone 2026-12-12).
    List<FanboxCreator> subscribed = const [];
    try {
      subscribed = await widget.loadSubscribedCreators?.call() ?? const [];
    } on Object catch (_) {
      subscribed = const [];
    }
    _subscribed = subscribed;
    _subscribedIds
      ..clear()
      ..addAll(subscribed.map((c) => c.creatorId));
    _loadingSubscribed = false;
    if (mounted) setState(() {});
    // §433 local subscriptions carry no profile image (only
    // creatorId + title are stored): enrich missing icons
    // from creator.get in the background, paint first.
    unawaited(_enrichSubscribedIcons(headers));
    // §156: Recommended is a guest read; start it now instead
    // of after the signed attempts, which can each spend
    // their WebView fallback first (phone 2026-12-12:
    // Recommended sat blank, Follows/New absent).
    final Future<void> recommendedLoad = () async {
      try {
        _recommended = await fetchFanboxRecommended(headers: headers);
        _recommendedError = null;
      } on Object catch (e) {
        _recommendedError = '$e';
      }
      _loadingRecommended = false;
      if (mounted) setState(() {});
    }();
    bool followsLoaded = false;
    Future<void> loadFollows() async {
      if (followsLoaded) return;
      followsLoaded = true;
      try {
        _following = await fetchFanboxFollowing(headers: headers);
        _unfollowedIds.clear();
        _followedIds
          ..clear()
          ..addAll(_following.map((c) => c.creatorId));
        _followingError = null;
      } on Object catch (e) {
        _following = const [];
        _followedIds.clear();
        _followingError = '$e';
      }
      _loadingFollows = false;
      if (mounted) setState(() {});
    }

    try {
      _newPosts = await fetchFanboxFeed(fanboxHomeFeedUrl, headers: headers);
      _newError = null;
    } on Object catch (e) {
      // New falls back to the followed creators' own feeds
      // (§304: the HAR following list is real even when the
      // signed post.listHome is rejected — their public
      // post.listCreator reads are guest reads), then the
      // locally subscribed ones, deduped by creator.
      await loadFollows();
      final List<FeedItem> fallback = [];
      final Set<String> fallbackCreators = {};
      for (final FanboxCreator c in [
        ..._following,
        ...subscribed,
      ].where((c) => fallbackCreators.add(c.creatorId)).take(10)) {
        try {
          fallback.addAll(
            await fetchFanboxFeed(
              fanboxCreatorFeedUrl(c.creatorId),
              headers: headers,
            ),
          );
        } on Object catch (_) {
          // One creator failing never hides the others.
        }
      }
      final Set<String> seen = {};
      _newPosts = fallback.where((i) => seen.add(i.link)).toList()
        ..sort(
          (a, b) => (b.published ?? DateTime(0)).compareTo(
            a.published ?? DateTime(0),
          ),
        );
      _newError = _newPosts.isEmpty ? '$e' : null;
    }
    _loadingNew = false;
    if (mounted) setState(() {});
    await loadFollows();
    await recommendedLoad;
    if (mounted) setState(() {});
  }

  Future<void> _enrichSubscribedIcons(Map<String, String>? headers) async {
    final List<FanboxCreator> missing = [
      for (final FanboxCreator c in _subscribed)
        if (c.iconUrl == null || c.iconUrl!.isEmpty) c,
    ];
    if (missing.isEmpty) return;
    final Map<String, FanboxCreator> fetched = {};
    await Future.wait([
      for (final FanboxCreator c in missing)
        () async {
          try {
            fetched[c.creatorId] = await fetchFanboxCreator(
              c.creatorId,
              headers: headers,
            );
          } on Object catch (_) {
            // Icon is decoration; subscription stays usable.
          }
        }(),
    ]);
    if (!mounted || fetched.isEmpty) return;
    setState(() {
      _subscribed = [
        for (final FanboxCreator c in _subscribed)
          if (fetched[c.creatorId] case final FanboxCreator real)
            c.copyWith(
              userId: real.userId,
              name: c.name == c.creatorId ? real.name : c.name,
              iconUrl: real.iconUrl,
              coverImageUrl: real.coverImageUrl,
              hasAdultContent: real.hasAdultContent,
            )
          else
            c,
      ];
    });
  }

  Future<void> _search() async {
    // §156: a slower earlier search (General) must never
    // overwrite a newer one (Feed/Users switch).
    final int generation = ++_searchGeneration;
    final String query = _searchController.text.trim();
    if (query.isEmpty) {
      setState(() {
        _results = null;
        _postResults = null;
        _searchError = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      if (_searchPosts && !_postScopeGeneral) {
        // Feed scope: only posts already in the followed feed.
        final String q = query.toLowerCase();
        _postResults = [
          for (final FeedItem item in _newPosts)
            if ('${item.title} ${item.summary} ${item.tags.join(' ')}'
                .toLowerCase()
                .contains(q))
              item,
        ];
        _results = null;
      } else if (_searchPosts) {
        // General scope: all of FANBOX, followed or not.
        final List<FeedItem> found = await searchFanboxPosts(
          query,
          headers: await fanboxSessionHeaders(context),
        );
        if (generation != _searchGeneration) return;
        _postResults = found;
        _results = null;
      } else {
        final FanboxSearchResults found = await searchFanbox(
          query,
          headers: await fanboxSessionHeaders(context),
        );
        if (generation != _searchGeneration) return;
        _results = found;
        _postResults = null;
      }
    } on Object catch (e) {
      if (generation != _searchGeneration) return;
      _searchError = '$e';
      _results = null;
      _postResults = null;
    }
    if (generation != _searchGeneration) return;
    if (mounted) setState(() => _searching = false);
  }

  Future<void> _toggleFollow(FanboxCreator c, bool followed) async {
    try {
      await setFanboxCreatorFollow(
        c,
        follow: !followed,
        headers: await fanboxSessionHeaders(context),
      );
      if (followed) {
        _followedIds.remove(c.creatorId);
        _unfollowedIds.add(c.creatorId);
        _following = _following
            .where((f) => f.creatorId != c.creatorId)
            .toList();
      } else {
        _followedIds.add(c.creatorId);
        _unfollowedIds.remove(c.creatorId);
        if (!_following.any((f) => f.creatorId == c.creatorId)) {
          _following = [c, ..._following];
        }
      }
      if (mounted) setState(() {});
    } on Object catch (e) {
      if (mounted) showFanboxWriteError(context, e);
    }
  }

  Future<void> _reconnect() async {
    await reconnectFanboxSession(context);
    if (mounted) await refresh();
  }

  /// Column error with the way out attached: a session
  /// failure offers the FANBOX capture itself, not just
  /// text telling the user to go find Edit account
  /// (phone 2026-12-11).
  Widget _errorTile(String title, String error) => ListTile(
    leading: const Icon(Icons.warning_amber),
    title: Text(title),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(error),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _reconnect,
          icon: const Icon(Icons.add),
          label: Text(context.tr('Reconnect FANBOX session')),
        ),
      ],
    ),
  );

  Widget _creatorTile(FanboxCreator c, {bool localSubscription = false}) {
    final bool realFollowed =
        !_unfollowedIds.contains(c.creatorId) &&
        (c.isFollowed || _followedIds.contains(c.creatorId));
    final bool subscribed =
        localSubscription ||
        (_subscribedIds.contains(c.creatorId) && !realFollowed);
    return ListTile(
      leading: c.iconUrl == null
          ? const Icon(Icons.person)
          : ClipOval(
              child: Image.network(
                c.iconUrl!,
                width: 40,
                height: 40,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Icon(Icons.person),
              ),
            ),
      title: Text(c.name),
      subtitle: Text('@${c.creatorId}${c.hasAdultContent ? ' · NSFW' : ''}'),
      trailing: subscribed
          ? Chip(
              avatar: Icon(Icons.check, size: 16),
              label: Text(context.tr('Subscribed')),
            )
          : !_hasFanboxSession
          ? null
          : FilledButton.tonal(
              onPressed: () => _toggleFollow(c, realFollowed),
              child: Text(realFollowed ? 'Following' : 'Follow'),
            ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FanboxCreatorPage(
            creatorId: c.creatorId,
            onSubscribe: widget.onSubscribe,
          ),
        ),
      ),
    );
  }

  void _openCreator(FanboxCreator c, {int tab = 0}) =>
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FanboxCreatorPage(
            creatorId: c.creatorId,
            initialTab: tab,
            onSubscribe: widget.onSubscribe,
          ),
        ),
      );

  /// One followed user in Follows: the user, plus their
  /// categories (Posts and the rest: Plan, Shop) opening the
  /// full profile straight into that section.
  Widget _followTile(FanboxCreator c, {bool localSubscription = false}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _creatorTile(c, localSubscription: localSubscription),
          Padding(
            padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
            child: Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.article, size: 16),
                  label: Text(context.tr('Posts')),
                  onPressed: () => _openCreator(c),
                ),
                ActionChip(
                  avatar: const Icon(Icons.volunteer_activism, size: 16),
                  label: const Text('Plan'),
                  onPressed: () => _openCreator(c, tab: 1),
                ),
                ActionChip(
                  avatar: const Icon(Icons.shopping_bag, size: 16),
                  label: Text(context.tr('Shop')),
                  onPressed: () => _openCreator(c, tab: 2),
                ),
              ],
            ),
          ),
        ],
      );

  /// Manage follows: the followed users in one list, each
  /// opening their full profile, with Remove unfollowing
  /// for real (§340 `follow.delete`).
  Future<void> _showManageFollows() async {
    if (_following.isEmpty && !_loading) await refresh();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(context.tr('Manage follows')),
          content: SizedBox(
            width: 480,
            child: _followingError != null && _following.isEmpty
                ? Text(_followingError!)
                : _following.isEmpty
                ? Text(
                    context.tr(
                      'No followed creators yet. Search above or follow someone from Recommended users.',
                    ),
                  )
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final FanboxCreator c in _following)
                        ListTile(
                          leading: c.iconUrl == null
                              ? const Icon(Icons.person)
                              : ClipOval(
                                  child: Image.network(
                                    c.iconUrl!,
                                    width: 40,
                                    height: 40,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) =>
                                        const Icon(Icons.person),
                                  ),
                                ),
                          title: Text(c.name),
                          subtitle: Text(
                            '@${c.creatorId}'
                            '${c.hasAdultContent ? ' · NSFW' : ''}',
                          ),
                          trailing: TextButton(
                            onPressed: () async {
                              await _toggleFollow(c, true);
                              if (dialogContext.mounted) {
                                setDialogState(() {});
                              }
                            },
                            child: Text(context.tr('Remove')),
                          ),
                          onTap: () {
                            Navigator.of(dialogContext).pop();
                            _openCreator(c);
                          },
                        ),
                    ],
                  ),
          ),
          actions: [
            if (_followingError != null && _following.isEmpty)
              FilledButton.icon(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  await _reconnect();
                },
                icon: const Icon(Icons.add),
                label: Text(context.tr('Reconnect FANBOX session')),
              ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(context.tr('Close')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _column(String title, List<Widget> children, {Widget? action}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                ?action,
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: children,
              ),
            ),
          ),
        ],
      );

  Widget _loadingTile(String label) => ListTile(
    leading: const SizedBox(
      width: 20,
      height: 20,
      child: CircularProgressIndicator(strokeWidth: 2),
    ),
    title: Text(label),
  );

  List<Widget> _followsChildren() => [
    if (_loadingFollows && _following.isEmpty && _followingError == null)
      _loadingTile('Loading your FANBOX follows…'),
    if (_followingError != null)
      _errorTile('Your FANBOX follows could not load', _followingError!),
    for (final FanboxCreator c in _following) _followTile(c),
    if (_following.isEmpty && _followingError == null && !_loadingFollows)
      ListTile(
        title: Text(context.tr('No followed creators yet')),
        subtitle: Text(
          context.tr('Search above or follow someone from Recommended users.'),
        ),
      ),
  ];

  List<Widget> _subscribedChildren() => [
    for (final FanboxCreator c in _subscribed)
      _followTile(c, localSubscription: true),
    if (_subscribed.isEmpty && !_loadingSubscribed)
      ListTile(
        title: Text(context.tr('No subscribed creators yet')),
        subtitle: Text(
          context.tr(
            'Subscribe to a creator and they will show here, separate from your FANBOX follows.',
          ),
        ),
      ),
  ];

  List<Widget> _newChildren() => [
    if (_loadingNew && _newPosts.isEmpty && _newError == null)
      _loadingTile('Loading new FANBOX posts…'),
    if (_newError != null)
      _errorTile('New FANBOX posts could not load', _newError!),
    for (final FeedItem item in _newPosts)
      FeedItemCard(
        item: item,
        readerContentBuilder: widget.readerContentBuilder,
      ),
    if (_newPosts.isEmpty && _newError == null && !_loadingNew)
      ListTile(title: Text(context.tr('No new posts from your follows'))),
  ];

  List<Widget> _recommendedChildren() => [
    if (_loadingRecommended &&
        _recommended.isEmpty &&
        _recommendedError == null)
      _loadingTile('Loading recommended users…'),
    if (_recommendedError != null)
      ListTile(
        leading: const Icon(Icons.warning_amber),
        title: Text(context.tr('Recommended users could not load')),
        subtitle: Text(_recommendedError!),
      ),
    for (final FanboxCreator c in _recommended)
      if (!_followedIds.contains(c.creatorId) &&
          !_subscribedIds.contains(c.creatorId))
        _creatorTile(c),
    if (_recommended.isEmpty &&
        _recommendedError == null &&
        !_loadingRecommended)
      ListTile(title: Text(context.tr('No recommended users'))),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _searchController,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: _searchPosts
                  ? 'Search posts'
                  : 'Search Creators and tags',
              prefixIcon: const Icon(Icons.search),
              suffixIcon:
                  _results == null &&
                      _postResults == null &&
                      _searchError == null
                  ? IconButton(
                      icon: const Icon(Icons.arrow_forward),
                      tooltip: context.tr('Search FANBOX'),
                      onPressed: _searching ? null : _search,
                    )
                  : IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: context.tr('Clear search'),
                      onPressed: () => setState(() {
                        _searchGeneration++;
                        _searching = false;
                        _searchController.clear();
                        _results = null;
                        _postResults = null;
                        _searchError = null;
                      }),
                    ),
            ),
            onSubmitted: (_) => _search(),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.person),
                    label: Text(context.tr('Users')),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.article),
                    label: Text(context.tr('Posts')),
                  ),
                ],
                selected: {_searchPosts},
                onSelectionChanged: (selection) {
                  setState(() {
                    _searchPosts = selection.single;
                    _results = null;
                    _postResults = null;
                    _searchError = null;
                  });
                  // §156 (phone 2026-12-12): switching Users ->
                  // Posts with a query already typed runs that
                  // search as posts; clearing the user results
                  // alone dropped the body back to the Follows
                  // tab, so post search looked broken.
                  if (_searchController.text.trim().isNotEmpty) _search();
                },
              ),
              if (_searchPosts)
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Feed')),
                    ButtonSegment(value: true, label: Text('General')),
                  ],
                  selected: {_postScopeGeneral},
                  onSelectionChanged: (selection) {
                    setState(() {
                      _postScopeGeneral = selection.single;
                      _postResults = null;
                      _searchError = null;
                    });
                    // §156: same for Feed <-> General.
                    if (_searchController.text.trim().isNotEmpty) _search();
                  },
                ),
            ],
          ),
        ),
        if (_loading || _searching) const LinearProgressIndicator(),
        Expanded(
          child: _searching && _postResults == null && _results == null
              ? const Center(child: CircularProgressIndicator())
              : _searchError != null && _postResults == null && _results == null
              ? ListView(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.warning_amber),
                      title: Text(
                        _searchPosts
                            ? 'FANBOX post search could not load'
                            : 'FANBOX search could not load',
                      ),
                      subtitle: Text(_searchError!),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: FilledButton(
                        onPressed: _search,
                        child: Text(context.tr('Try again')),
                      ),
                    ),
                  ],
                )
              : _postResults != null
              ? ListView(
                  children: [
                    for (final FeedItem item in _postResults!)
                      FeedItemCard(
                        item: item,
                        readerContentBuilder: widget.readerContentBuilder,
                      ),
                    if (_postResults!.isEmpty)
                      ListTile(
                        title: Text(
                          _postScopeGeneral
                              ? 'No FANBOX posts found'
                              : 'No posts in your feed match',
                        ),
                      ),
                  ],
                )
              : _results != null
              ? ListView(
                  children: [
                    for (final FanboxCreator c in _results!.creators)
                      _creatorTile(c),
                    for (final ({String tag, int count}) t in _results!.tags)
                      ListTile(
                        leading: const Icon(Icons.tag),
                        title: Text('#${t.tag}'),
                        subtitle: Text('${t.count} posts'),
                        trailing: const Icon(Icons.add),
                        onTap: widget.onSubscribe == null
                            ? null
                            : () => widget.onSubscribe!(
                                fanboxTagFeedUrl(t.tag),
                                '$fanboxFeedTitle #${t.tag}',
                              ),
                      ),
                    if (_results!.creators.isEmpty && _results!.tags.isEmpty)
                      ListTile(
                        title: Text(context.tr('No creators or tags found')),
                      ),
                  ],
                )
              : LayoutBuilder(
                  builder: (context, constraints) =>
                      constraints.maxWidth >= 1200
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_hasFanboxSession) ...[
                              Expanded(child: _column('New', _newChildren())),
                              const VerticalDivider(width: 1),
                            ],
                            Expanded(
                              child: _column(
                                'Recommended users',
                                _recommendedChildren(),
                              ),
                            ),
                            const VerticalDivider(width: 1),
                            Expanded(
                              child: _column(
                                'Subscribed',
                                _subscribedChildren(),
                              ),
                            ),
                            if (_hasFanboxSession) ...[
                              const VerticalDivider(width: 1),
                              Expanded(
                                child: _column(
                                  'Follows',
                                  _followsChildren(),
                                  action: OutlinedButton.icon(
                                    onPressed: _showManageFollows,
                                    icon: const Icon(Icons.people, size: 18),
                                    label: Text(context.tr('Manage follows')),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        )
                      : DefaultTabController(
                          length: _hasFanboxSession ? 4 : 2,
                          child: Column(
                            children: [
                              TabBar(
                                isScrollable: true,
                                tabs: [
                                  if (_hasFanboxSession) const Tab(text: 'New'),
                                  const Tab(text: 'Recommended users'),
                                  const Tab(text: 'Subscribed'),
                                  if (_hasFanboxSession)
                                    const Tab(text: 'Follows'),
                                ],
                              ),
                              Expanded(
                                child: TabBarView(
                                  children: [
                                    if (_hasFanboxSession)
                                      _column('New', _newChildren()),
                                    _column(
                                      'Recommended users',
                                      _recommendedChildren(),
                                    ),
                                    _column(
                                      'Subscribed',
                                      _subscribedChildren(),
                                    ),
                                    if (_hasFanboxSession)
                                      _column(
                                        'Follows',
                                        _followsChildren(),
                                        action: OutlinedButton.icon(
                                          onPressed: _showManageFollows,
                                          icon: const Icon(
                                            Icons.people,
                                            size: 18,
                                          ),
                                          label: Text(
                                            context.tr('Manage follows'),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
        ),
      ],
    );
  }
}

/// Follow button on the FANBOX creator profile (§316,
/// phone 2026-12-13): same §312 live-session write as like
/// and Recommended/search follow — never a saved-cookie-only
/// route with a generic "connect the session" notice after
/// Okami already connected FANBOX via Edit Pixiv → FANBOX.
/// Following state is widget state (not recreated per build)
/// and flips only after FANBOX answers. §340 HAR verified
/// `follow.delete`, so Following tap unfollows for real.
/// A real session
/// failure offers Sign in straight into the FANBOX capture
/// via [showFanboxWriteError].
class FanboxProfileFollowButton extends StatefulWidget {
  const FanboxProfileFollowButton({
    super.key,
    required this.creator,
    this.onFollow,
    this.onUnfollow,
  });

  final FanboxCreator creator;

  /// Test seams; production writes through
  /// [setFanboxCreatorFollow] with the session headers.
  final Future<void> Function(FanboxCreator creator)? onFollow;
  final Future<void> Function(FanboxCreator creator)? onUnfollow;

  @override
  State<FanboxProfileFollowButton> createState() =>
      _FanboxProfileFollowButtonState();
}

class _FanboxProfileFollowButtonState extends State<FanboxProfileFollowButton> {
  late bool _followed = widget.creator.isFollowed;
  bool _busy = false;

  @override
  void didUpdateWidget(FanboxProfileFollowButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.creator.creatorId != widget.creator.creatorId) {
      _followed = widget.creator.isFollowed;
    }
  }

  Future<void> _toggle() async {
    if (_busy) return;
    final bool follow = !_followed;
    setState(() => _busy = true);
    try {
      final Future<void> Function(FanboxCreator)? seam = follow
          ? widget.onFollow
          : widget.onUnfollow;
      if (seam != null) {
        await seam(widget.creator);
      } else {
        await setFanboxCreatorFollow(
          widget.creator,
          follow: follow,
          headers: await fanboxSessionHeaders(context),
        );
      }
      if (mounted) setState(() => _followed = follow);
    } on Object catch (e) {
      if (mounted) showFanboxWriteError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // §345: no Follow button without a FANBOX session
    // (test seams count as signed in).
    if (widget.onFollow == null && widget.onUnfollow == null) {
      return FutureBuilder<Map<String, String>?>(
        future: fanboxSessionHeaders(context),
        builder: (context, snapshot) =>
            snapshot.data == null ? const SizedBox.shrink() : _button(),
      );
    }
    return _button();
  }

  Widget _button() {
    // §623: labeled like every other Follow — a bare
    // person icon with only a tooltip was ambiguous.
    return Tooltip(
      message: _followed
          ? 'Following on FANBOX — tap to unfollow'
          : 'Follow on FANBOX',
      child: FilledButton.tonalIcon(
        onPressed: _busy ? null : _toggle,
        icon: Icon(_followed ? Icons.how_to_reg : Icons.person_add),
        label: Text(_followed ? 'Following' : 'Follow'),
      ),
    );
  }
}

/// Creator profile with Posts / Plan / Shop sections (HAR
/// 2026-12-11). Shop items are BOOTH links: tapping one
/// opens it in Gallery, not the browser.
class FanboxCreatorPage extends StatelessWidget {
  const FanboxCreatorPage({
    super.key,
    required this.creatorId,
    this.onSubscribe,
    this.initialTab = 0,
  });
  final String creatorId;
  final Future<void> Function(String url, String title)? onSubscribe;

  /// 0 Posts, 1 Plan, 2 Shop: Follows opens a user straight
  /// into the category tapped there (Okami 2026-12-11).
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<
      ({FanboxCreatorProfile profile, List<FeedItem> posts})
    >(
      future: () async {
        final Map<String, String>? headers = await fanboxSessionHeaders(
          context,
        );
        final FanboxCreatorProfile profile = await fetchFanboxCreatorProfile(
          creatorId,
          headers: headers,
        );
        List<FeedItem> posts = const [];
        try {
          posts = await fetchFanboxFeed(
            fanboxCreatorFeedUrl(creatorId),
            headers: headers,
          );
        } on Object catch (_) {}
        return (profile: profile, posts: posts);
      }(),
      builder: (context, snapshot) {
        final FanboxCreator? creator = snapshot.data?.profile.creator;
        return DefaultTabController(
          length: 3,
          initialIndex: initialTab.clamp(0, 2),
          child: Scaffold(
            appBar: AppBar(
              title: Text(creator?.name ?? '@$creatorId'),
              actions: [
                // Browse + Copy link on top (Okami 2026-12-11):
                // the creator's FANBOX page, one tap away.
                BrowseCopyLinkActions(url: fanboxCreatorUrl(creatorId)),
                if (creator != null)
                  FanboxProfileFollowButton(creator: creator),
                if (onSubscribe != null)
                  IconButton(
                    icon: const Icon(Icons.add),
                    tooltip: context.tr('Subscribe to creator'),
                    onPressed: () => onSubscribe!(
                      fanboxCreatorFeedUrl(creatorId),
                      '$fanboxFeedTitle @$creatorId',
                    ),
                  ),
              ],
              bottom: const TabBar(
                tabs: [
                  Tab(text: 'Posts'),
                  Tab(text: 'Plan'),
                  Tab(text: 'Shop'),
                ],
              ),
            ),
            body: snapshot.hasError
                ? Center(child: Text('${snapshot.error}'))
                : !snapshot.hasData
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    children: [
                      ListView(
                        children: [
                          if (creator!.coverImageUrl != null)
                            Image.network(
                              creator.coverImageUrl!,
                              height: 160,
                              fit: BoxFit.cover,
                            ),
                          ListTile(
                            leading: creator.iconUrl == null
                                ? const Icon(Icons.person)
                                : ClipOval(
                                    child: Image.network(
                                      creator.iconUrl!,
                                      width: 48,
                                      height: 48,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) =>
                                          const Icon(Icons.person),
                                    ),
                                  ),
                            title: Text(creator.name),
                            subtitle: Text(
                              '@${creator.creatorId}'
                              '${creator.hasAdultContent ? ' · NSFW' : ''}',
                            ),
                          ),
                          if (creator.description.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(creator.description),
                            ),
                          for (final String link in creator.profileLinks)
                            ListTile(
                              leading: const Icon(Icons.link),
                              title: Text(link),
                              trailing: BrowseCopyLinkActions(url: link),
                              onTap: () => openInlineLink(context, link),
                            ),
                          for (final FeedItem item in snapshot.data!.posts)
                            FeedItemCard(item: item),
                        ],
                      ),
                      ListView(
                        children: [
                          for (final FanboxPlan plan
                              in snapshot.data!.profile.plans)
                            ListTile(
                              leading: plan.coverImageUrl == null
                                  ? const Icon(Icons.volunteer_activism)
                                  : Image.network(
                                      plan.coverImageUrl!,
                                      width: 64,
                                      fit: BoxFit.cover,
                                    ),
                              title: Text('${plan.title} · ¥${plan.fee}/month'),
                              subtitle: Text(plan.description),
                            ),
                          if (snapshot.data!.profile.plans.isEmpty)
                            ListTile(title: Text(context.tr('No plans'))),
                        ],
                      ),
                      ListView(
                        children: [
                          for (final FanboxShopItem item
                              in snapshot.data!.profile.shopItems)
                            ListTile(
                              leading: item.imageUrl == null
                                  ? const Icon(Icons.shopping_bag)
                                  : Image.network(
                                      item.imageUrl!,
                                      width: 64,
                                      fit: BoxFit.cover,
                                    ),
                              title: Text(item.name),
                              subtitle: Text(
                                '${item.price}${item.adult ? ' · NSFW' : ''} · BOOTH',
                              ),
                              onTap: () => openInlineLink(context, item.url),
                            ),
                          if (snapshot.data!.profile.shopItems.isEmpty)
                            ListTile(
                              title: Text(context.tr('No BOOTH shop items')),
                            ),
                        ],
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

/// The status dot of one Feeds source (task 12), the same
/// dot Gallery sources carry ([IdentityStatusDot]): green
/// when its last load answered, red when it failed, amber
/// while it has not loaded yet this session.
IdentityStatus feedSourceStatus({
  required bool loaded,
  required String? error,
}) {
  if (!loaded) return IdentityStatus.warning;
  return error == null ? IdentityStatus.ok : IdentityStatus.error;
}

/// One feed's fetch outcome: its items, or the readable error
/// when the fetch failed (shown as a card, never a crash — one
/// dead feed must not hide the others).
class _FeedLoad {
  const _FeedLoad({required this.feed, this.items = const [], this.error});

  final FeedSubscription feed;

  final List<FeedItem> items;

  final String? error;
}

class _FeedsData {
  const _FeedsData({
    required this.feeds,
    required this.loads,
    this.journals = const [],
  });

  final List<FeedSubscription> feeds;

  final List<_FeedLoad> loads;

  /// The user's journal entries (notes of type journal only),
  /// newest first by updated date (see [_FeedsPageState._load]).
  final List<StudioNote> journals;
}

/// Which feed source the Feeds stream shows: everything, one
/// subscribed feed, journals or stories (round 25 — journals
/// are one more feed source: their entries merge into the
/// stream with their journal card, see
/// [_FeedsPageState._mergedItems]; build 2 adds stories the
/// same way).
enum FeedSourceKind { all, feed, journals, stories }

@immutable
class FeedSourceFilter {
  const FeedSourceFilter.all() : kind = FeedSourceKind.all, feed = null;

  const FeedSourceFilter.feed(this.feed) : kind = FeedSourceKind.feed;

  const FeedSourceFilter.journals()
    : kind = FeedSourceKind.journals,
      feed = null;

  const FeedSourceFilter.stories() : kind = FeedSourceKind.stories, feed = null;

  final FeedSourceKind kind;

  /// The subscribed feed, when [kind] is [FeedSourceKind.feed].
  final FeedSubscription? feed;

  bool get isAll => kind == FeedSourceKind.all;

  /// The sources the selector sheet offers: All + each
  /// subscribed feed + Journals + Stories (journals and
  /// stories are two more feed sources — see
  /// [FeedSourceFilter.journals] and
  /// [FeedSourceFilter.stories]).
  static List<FeedSourceFilter> availableSources(
    List<FeedSubscription> feeds, {
    bool includeJournals = true,
  }) => [
    const FeedSourceFilter.all(),
    for (final FeedSubscription feed in feeds) FeedSourceFilter.feed(feed),
    if (includeJournals) const FeedSourceFilter.journals(),
  ];

  /// Whether a fetched feed belongs in this source: every feed
  /// for All, only the selected feed for a feed source. The
  /// journals and stories kinds match no feed — their rows are
  /// gated separately (see [_FeedsPageState._visibleJournals]
  /// and [_FeedsPageState._visibleStories]), not through the
  /// feed loads.
  bool matches(FeedSubscription feed) => switch (kind) {
    FeedSourceKind.all => true,
    FeedSourceKind.feed => this.feed?.url == feed.url,
    FeedSourceKind.journals || FeedSourceKind.stories => false,
  };

  @override
  bool operator ==(Object other) =>
      other is FeedSourceFilter &&
      other.kind == kind &&
      other.feed?.url == feed?.url;

  @override
  int get hashCode => Object.hash(kind, feed?.url);
}

/// The feeds-mode Home and the `/feeds` page: the subscribed
/// feeds' items as a single chronological stream of Cards (round
/// 25 — the old grid/list toggle is gone; `Settings.feedLayout`
/// is dormant), newest first across all feeds.
///
/// Feeds are fetched live on open and on manual refresh only —
/// there is no background refresh (see FEEDS.md). Tapping an
/// item opens the in-app reader ([FeedReaderPage]) instead of
/// the browser. [manage] controls the manage-feeds button:
/// the `/feeds` route shows it, the Home route does not (Home is
/// the reading view; managing lives on the Feeds page).
/// [initialCategory] pre-filters the page to one category — the
/// drawer category entries (`/feeds/news` and friends) open the
/// page this way, while the plain `/feeds` entry shows all.
/// The source selector ([FeedSourceFilter]) narrows the stream
/// to one subscribed feed, to journals or to stories; it
/// composes with the category chips (both filters apply — see
/// [_FeedsPageState._visibleLoads], [_FeedsPageState
/// ._visibleJournals] and [_FeedsPageState._visibleStories]):
/// journals and stories carry their own feed category, picked
/// when they are created, so a category chip hides the ones
/// filed under another category. [fanboxOnly] is the FANBOX
/// section (Okami 2026-12-11: complete enough for its own
/// drawer entry below New Comics): the same page and the
/// same per-profile creator feeds, narrowed to FANBOX
/// subscriptions only — no journals, no tag posts, no other
/// feeds — with its own add-creator field.
class FeedsPage extends StatefulWidget {
  const FeedsPage({
    super.key,
    this.manage = true,
    this.client,
    this.furAffinityFeedSource,
    this.tagSource,
    this.initialCategory,
    this.fanboxOnly = false,
    this.readerContentBuilder,
    this.embedded = false,
  });

  /// §1080: inside the browser-style new tab's right
  /// pane — recent feeds without its own app bar or
  /// drawer (the new tab carries both).
  final bool embedded;

  final bool manage;

  /// Test seam: a client answering with fixtures instead of the
  /// network. Production passes nothing and gets a real client.
  final FeedClient? client;

  /// Test seam: the FurAffinity feed source answering instead of
  /// the live one (which needs a signed-in FurAffinity identity).
  /// Production passes nothing and the page resolves it from the
  /// stored identities.
  final FurAffinityFeedSource? furAffinityFeedSource;

  /// Test seam: the tag-posts source answering instead of the
  /// live one (see [NewSubmissionsSource]). Production passes
  /// nothing and the page builds a real one from the stored
  /// identities.
  final NewSubmissionsSource? tagSource;

  final FeedCategory? initialCategory;

  /// The FANBOX section: only the subscribed FANBOX creator
  /// feeds (see the class doc).
  final bool fanboxOnly;

  /// Test seam: builds the reader's content area instead of the
  /// platform WebView. Forwarded to [FeedReaderPage].
  final Widget Function(BuildContext context, FeedItem item)?
  readerContentBuilder;

  @override
  State<FeedsPage> createState() => _FeedsPageState();
}

/// One row of the merged Feeds stream: a feed item (with its
/// feed), a journal entry or a story — exactly one of the three.
typedef _StreamRow = ({
  FeedItem? item,
  FeedSubscription? feed,
  StudioNote? journal,
  CharacterStory? story,
});

class _FeedsPageState extends State<FeedsPage> {
  late final FeedRepository _repository = FeedRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final FeedClient _client = widget.client ?? FeedClient();

  /// The studio store, for the journal entries that merge into
  /// the stream (see [_load]).
  late final StudioRepository _studioRepository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  /// The characters store, for the stories that merge into the
  /// stream (see [_load]).
  late final CharacterRepository _characterRepository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  /// The FurAffinity feed source built for the signed-in
  /// FurAffinity identity (see [_cachedFaFeedSource]): cached
  /// across refreshes so the throwaway client built for a
  /// non-active identity is not rebuilt — and its Dio not leaked
  /// — on every load. Rebuilt when the identity changes, closed
  /// in [dispose]. Null while no FurAffinity account is signed in.
  FurAffinityFeedSource? _faFeedSource;

  /// The identity [_faFeedSource] was built for.
  int? _faFeedSourceIdentityId;

  /// The tag-posts source for the main feed's ON-toggle tags
  /// (dedicated build 3, Part 3 — see [NewSubmissionsSource]):
  /// owned by this page unless the test injected one through
  /// [FeedsPage.tagSource] — only the owned one is disposed
  /// here. The main feed shows ONLY the tags whose toggle is ON;
  /// OFF tags stay in New Submissions (see [_loadTagFeed]).
  ///
  /// Lazily created on first use and kept nullable: a `late
  /// final` here would be initialized by [dispose] whenever the
  /// page is disposed before [_load] reaches [_loadTagFeed],
  /// and its `context.read` then throws on the deactivated
  /// element ("Looking up a deactivated widget's ancestor is
  /// unsafe").
  NewSubmissionsSource? _ownedTagSource;

  NewSubmissionsSource get _tagSource =>
      widget.tagSource ??
      (_ownedTagSource ??= NewSubmissionsSource(
        storage: context.read<AppStorage>(),
        subscriptions: TagSubscriptionRepository(
          database: context.read<AppStorage>().sqlite,
        ),
        identities: IdentityRepository(context.read<AppStorage>().sqlite),
        activeClient: _maybeClient(context),
      ));

  /// The active client, or null when the tree provides none
  /// (a bare test context) — the tag source still loads, through
  /// throwaway clients only.
  static Client? _maybeClient(BuildContext context) {
    try {
      return context.read<Client>();
    } on Object catch (_) {
      return null;
    }
  }

  /// Progressive stream state (Okami 2026-12-11): Feeds used
  /// to await EVERY source before first paint, so one slow
  /// source held the whole section on the spinner. Now local
  /// journals paint first and each source merges in as it
  /// lands; [_loading] only drives a slim progress bar once
  /// something is on screen.
  _FeedsData? _data;
  bool _loading = true;
  Object? _loadError;
  int _loadGeneration = 0;

  FeedCategory? _filter;

  /// True when the stream shows the downloaded items (the
  /// Saved chip) instead of the live feeds: the saved marks as
  /// cards, newest download first (see [_savedStream]). The
  /// category filter is cleared while Saved is on — a saved
  /// mark carries no feed category.
  bool _savedOnly = false;

  /// The saved marks the Saved view shows, loaded when the
  /// chip is picked and reloaded on every mark write (see
  /// [_refreshSavedMarks]).
  Future<List<FeedMark>>? _savedMarksFuture;

  /// The source selector's current choice (All by default).
  /// Composes with [_filter]: both apply to the merged stream
  /// (see [_visibleLoads]).
  FeedSourceFilter _source = const FeedSourceFilter.all();

  /// Journals reloaded by the notes-only signal (see
  /// [_refreshJournals]): null means "use the journals from the
  /// last full [_load]" — a full refresh resets it.
  List<StudioNote>? _journalsOverride;

  /// Stories reloaded by the characters signal (see
  /// [_refreshStories]) — same override rule as journals.
  List<CharacterStory>? _storiesOverride;

  bool _fanboxFollowingAttempted = false;
  final GlobalKey<FanboxHomeBodyState> _fanboxHomeKey = GlobalKey();

  Future<void> _load() async {
    final int generation = ++_loadGeneration;
    bool current() => mounted && generation == _loadGeneration;
    if (mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      // FANBOX recognizes who you already follow (Okami
      // 2026-12-11): an empty FANBOX section with a saved
      // FANBOX cookie imports the followed creators + home
      // once, instead of showing "No FANBOX creators yet".
      // Only when nothing is subscribed, so removing a
      // creator later is respected.
      if (widget.fanboxOnly && !_fanboxFollowingAttempted) {
        _fanboxFollowingAttempted = true;
        final List<FeedSubscription> existing = await _repository.all();
        if (!existing.any((f) => isFanboxFeedUrl(f.url))) {
          // A failed import (no FANBOX cookie yet) may retry
          // on the next manual refresh after reconnecting.
          if (await _importFanboxFollowing() != null) {
            _fanboxFollowingAttempted = false;
          }
        }
      }
      final List<FeedSubscription> allFeeds = await _repository.all();
      final List<FeedSubscription> feeds = widget.fanboxOnly
          ? [
              for (final FeedSubscription feed in allFeeds)
                if (isFanboxFeedUrl(feed.url)) feed,
            ]
          : allFeeds;
      // Journals are one more feed source: every journal entry
      // (notes of type journal only — plain notes stay out of
      // the stream) joins the merged stream, newest first by
      // updated date (the same order the Journal page lists
      // them in).
      final List<StudioNote> journals = widget.fanboxOnly
          ? const []
          : (await _studioRepository.allNotes())
                .where((note) => note.isJournal)
                .toList();
      // Stories/Fanfics/Characters do NOT appear in Feeds
      // (Okami 2026-12-08): they live in Fiction. Their data
      // and marks are untouched.
      final List<_FeedLoad> loads = [];
      void emit() {
        if (!current()) return;
        setState(() {
          _data = _FeedsData(
            feeds: [
              ...feeds,
              if (loads.any((l) => l.feed.url == tagFeedSubscription().url))
                tagFeedSubscription(),
            ],
            loads: List.of(loads),
            journals: journals,
          );
        });
      }

      // Local journals (and the subscription list) paint at
      // once; network sources merge in below as they land.
      emit();
      // Tag posts run concurrently, not after every feed.
      final Future<void> tagFuture = widget.fanboxOnly
          ? Future<void>.value()
          : _loadTagFeed().then((tagLoad) {
              if (tagLoad != null) {
                loads.add(tagLoad);
                emit();
              }
            });
      await Future.wait(
        feeds
            .map((feed) async {
              // The FurAffinity feed is not a URL: it loads in-app from
              // the watched-submissions home feed (see
              // [FurAffinityFeedSource]) — never through FeedClient.
              if (isFurAffinityFeedUrl(feed.url)) {
                return _loadFurAffinityFeed(feed);
              }
              // §669: Picarto live feed — guest, or as the
              // signed-in Picarto account from Manage
              // multimedia accounts (credential shared,
              // Feeds/Multimedia state never mixed).
              if (isPicartoFeedUrl(feed.url) ||
                  isPicartoShopFeedUrl(feed.url) ||
                  isPicartoCommissionsFeedUrl(feed.url)) {
                try {
                  String? token;
                  try {
                    final List<StreamingSource> accounts =
                        await StreamingSourcesRepository(
                          database: context.read<AppStorage>().sqlite,
                        ).all();
                    for (final StreamingSource account in accounts) {
                      if (account.kind == StreamingSourceKind.picarto &&
                          account.isSignedIn) {
                        token = account.secret;
                        break;
                      }
                    }
                  } on Object {
                    token = null;
                  }
                  final FeedParseResult result = isPicartoFeedUrl(feed.url)
                      ? await fetchPicartoFeed(token: token, nsfw: feed.nsfw)
                      : await fetchPicartoCatalogFeed(
                          feed.url,
                          token: token,
                          nsfw: feed.nsfw,
                        );
                  return _FeedLoad(feed: feed, items: result.items);
                } on Object catch (error) {
                  return _FeedLoad(feed: feed, error: '$error');
                }
              }
              if (isDeviantArtWatchFeedUrl(feed.url)) {
                // Followed entries (journals/status updates) through
                // the official API with the saved Gallery session —
                // never the website session/CSRF route.
                try {
                  final List<Identity> identities = await context
                      .read<IdentityClient>()
                      .all();
                  Identity? identity;
                  for (final Identity e in identities) {
                    if (!isDeviantArtHost(e.host)) continue;
                    if (hasDeviantArtSession(e.headers)) {
                      identity = e;
                      break;
                    }
                    identity ??= e;
                  }
                  final List<FeedItem> items = await fetchDeviantArtWatchFeed(
                    feed.url,
                    headers: identity?.headers,
                  );
                  return _FeedLoad(
                    feed: feed,
                    items: [
                      for (final FeedItem item in items)
                        if (item.nsfw == feed.nsfw)
                          item
                        else
                          item.copyWith(nsfw: feed.nsfw),
                    ],
                  );
                } on Object catch (error) {
                  return _FeedLoad(feed: feed, error: '$error');
                }
              }
              if (soFurryFeedVariantForUrl(feed.url) != null) {
                final IdentityClient identityClient = context
                    .read<IdentityClient>();
                try {
                  final List<Identity> identities = await identityClient.all();
                  Identity? identity;
                  for (final Identity e in identities) {
                    if (!isSoFurryHost(e.host)) continue;
                    if (identity == null ||
                        (e.username != null &&
                            soFurryWebsiteCookie(e.headers) != null) ||
                        (identity.username == null && e.username != null)) {
                      identity = e;
                    }
                  }
                  final List<FeedItem> items = await fetchSoFurryFeed(
                    cookie: identity == null
                        ? null
                        : soFurryWebsiteCookie(identity.headers),
                    variant: soFurryFeedVariantForUrl(feed.url),
                  );
                  return _FeedLoad(feed: feed, items: items);
                } on Object catch (error) {
                  try {
                    final List<Identity> identities = await identityClient
                        .all();
                    for (final Identity e in identities) {
                      if (isSoFurryHost(e.host) && e.username != null) {
                        if (mounted) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) {
                              unawaited(
                                maybeOpenSoFurryWebsiteSession(context, e),
                              );
                            }
                          });
                        }
                        break;
                      }
                    }
                  } on Object catch (_) {}
                  return _FeedLoad(feed: feed, error: '$error');
                }
              }
              // §695: Newgrounds social/user feed — read
              // in-app from newgrounds.com/social with the
              // saved website session of the Newgrounds
              // account, like SoFurry/FurAffinity. No
              // session = honest sign-in error, never the
              // public RSS dressed as the user feed.
              if (isNewgroundsUserFeedUrl(feed.url)) {
                try {
                  final List<Identity> identities = await context
                      .read<IdentityClient>()
                      .all();
                  Identity? identity;
                  for (final Identity e in identities) {
                    if (!isNewgroundsHost(e.host)) continue;
                    if (identity == null ||
                        (e.username != null &&
                            hasNewgroundsSession(e.headers)) ||
                        (identity.username == null && e.username != null)) {
                      identity = e;
                    }
                  }
                  final List<FeedItem> items = await fetchNewgroundsSocialFeed(
                    headers: identity?.headers,
                    nsfw: feed.nsfw,
                    favourites: isNewgroundsFavouritesFeedUrl(feed.url),
                  );
                  return _FeedLoad(feed: feed, items: items);
                } on Object catch (error) {
                  return _FeedLoad(feed: feed, error: '$error');
                }
              }
              if (feed.url == tailspaceFeedUrl) {
                final IdentityClient identityClient = context
                    .read<IdentityClient>();
                try {
                  final List<Identity> identities = await identityClient.all();
                  Identity? identity;
                  for (final Identity e in identities) {
                    if (!isTailspaceHost(e.host)) continue;
                    if (identity == null ||
                        (e.username != null &&
                            hasCustomHostSession(e.headers)) ||
                        (identity.username == null && e.username != null)) {
                      identity = e;
                    }
                  }
                  final List<FeedItem> items = await fetchTailspaceFeed(
                    cookie: customHostCookieHeader(identity?.headers),
                  );
                  return _FeedLoad(feed: feed, items: items);
                } on Object catch (error) {
                  try {
                    final List<Identity> identities = await identityClient
                        .all();
                    for (final Identity e in identities) {
                      if (isTailspaceHost(e.host) && e.username != null) {
                        if (mounted) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) {
                              unawaited(
                                maybeOpenTailspaceWebsiteSession(context, e),
                              );
                            }
                          });
                        }
                        break;
                      }
                    }
                  } on Object catch (_) {}
                  return _FeedLoad(feed: feed, error: '$error');
                }
              }
              if (isFanboxFeedUrl(feed.url)) {
                try {
                  final List<FeedItem> items = await fetchFanboxFeed(
                    feed.url,
                    headers: await fanboxSessionHeaders(context),
                  );
                  return _FeedLoad(feed: feed, items: items);
                } on Object catch (error) {
                  return _FeedLoad(feed: feed, error: '$error');
                }
              }
              if (feed.url.startsWith('booth://')) {
                // BOOTH moved to Gallery (Okami 2026-12-11); a
                // subscription from its brief feed round no longer
                // loads here.
                return _FeedLoad(
                  feed: feed,
                  error:
                      'BOOTH is a Gallery source now: add BOOTH in '
                      'Gallery sources and search user:<shop>. '
                      'This feed subscription can be removed.',
                );
              }
              if (pixivFeedVariantForUrl(feed.url) != null) {
                final IdentityClient identityClient = context
                    .read<IdentityClient>();
                final AppStorage storage = context.read<AppStorage>();
                try {
                  final List<Identity> identities = await identityClient.all();
                  Identity? identity;
                  for (final Identity e in identities) {
                    if (!isPixivHost(e.host) && !isBoothHost(e.host)) continue;
                    // Prefer the identity carrying the saved
                    // session (username or not), then a named one:
                    // picking a guest identity first made every
                    // stacc card answer with a bot check although
                    // a session was saved (Okami 2026-12-11).
                    final bool better =
                        identity == null ||
                        (hasPixivSession(e.headers) &&
                            !hasPixivSession(identity.headers)) ||
                        (hasPixivSession(e.headers) ==
                                hasPixivSession(identity.headers) &&
                            identity.username == null &&
                            e.username != null);
                    if (better) identity = e;
                  }
                  // Same transport as Gallery: the identity's own
                  // Dio (captured browser agent, dart:io adapter,
                  // transport-strip retry), not a bare Dio with
                  // only the Cookie header.
                  final Dio? dio = identity == null
                      ? null
                      : createDefaultDio(identity);
                  // Block is one local denylist shared by Pixiv
                  // general and R-18: union both variants' rows
                  // (syncing them) so a blocked user stays out
                  // of the feed whichever variant saved the block.
                  final Set<int> blockedUserIds = {};
                  try {
                    final TraitsRepository traitsRepository = TraitsRepository(
                      storage.sqlite,
                    );
                    for (final Identity e in identities) {
                      if (!isPixivHost(e.host)) continue;
                      final Traits? traits =
                          await traitsRepository.syncPixivDenylist(e.id) ??
                          await traitsRepository.getOrNull(e.id);
                      if (traits != null) {
                        blockedUserIds.addAll(
                          pixivBlockedUserIds(traits.denylist),
                        );
                      }
                    }
                  } on Object {
                    // No traits readable: feed still loads.
                  }
                  try {
                    final List<FeedItem> items = await fetchPixivFeed(
                      headers: identity?.headers,
                      dio: dio,
                      variant: pixivFeedVariantForUrl(feed.url)!,
                      blockedUserIds: blockedUserIds,
                    );
                    return _FeedLoad(feed: feed, items: items);
                  } finally {
                    dio?.close();
                  }
                } on Object catch (error) {
                  return _FeedLoad(feed: feed, error: '$error');
                }
              }
              final String? fListPage = fListGroupsFeedPageUrl(feed.url);
              if (fListPage != null) {
                try {
                  final Dio dio = Dio();
                  try {
                    final FListGroupListing listing =
                        await fetchFListGroupListing(
                          dio,
                          fListPage,
                          headers: await fListSessionHeaders(context),
                        );
                    return _FeedLoad(
                      feed: feed,
                      items: fListGroupFeedItems(listing, feedUrl: feed.url),
                    );
                  } finally {
                    dio.close();
                  }
                } on Object catch (error) {
                  return _FeedLoad(feed: feed, error: '$error');
                }
              }
              try {
                final FeedParseResult result = await _client.fetchFeed(
                  feed.url,
                  nsfw: feed.nsfw,
                );
                // Keep the stored title in sync with the feed's own
                // title: a feed that renames itself renames its card
                // header and source-sheet row, without touching the
                // URL or category.
                final String? fetchedTitle = result.title?.trim();
                if (fetchedTitle != null &&
                    fetchedTitle.isNotEmpty &&
                    fetchedTitle != feed.title) {
                  await _repository.update(feed.copyWith(title: fetchedTitle));
                }
                return _FeedLoad(
                  feed: feed,
                  items: [
                    for (final FeedItem item in result.items)
                      if (item.nsfw == feed.nsfw)
                        item
                      else
                        item.copyWith(nsfw: feed.nsfw),
                  ],
                );
              } on FeedParseException catch (error) {
                return _FeedLoad(feed: feed, error: error.message);
              }
            })
            .map(
              (future) => future.then((load) {
                loads.add(load);
                emit();
              }),
            ),
      );
      await tagFuture;
      if (current()) {
        setState(() => _loading = false);
      }
    } on Object catch (error) {
      if (current()) {
        setState(() {
          _loading = false;
          if (_data == null) _loadError = error;
        });
      }
    }
  }

  /// One tag-posts load: the ON-toggle tags' posts as feed items
  /// (see [NewSubmissionsSource.fetchFeedItems]), or null when
  /// no tag has its toggle ON — then the virtual feed stays out
  /// of the stream entirely. A failed fetch is the feed's error
  /// card, never a silent empty feed (one dead source must not
  /// hide the others).
  Future<_FeedLoad?> _loadTagFeed() async {
    try {
      if (!await _tagSource.hasAddToFeedTags()) return null;
      final List<FeedItem> items = await _tagSource.fetchFeedItems();
      return _FeedLoad(feed: tagFeedSubscription(), items: items);
    } on Object catch (error) {
      return _FeedLoad(
        feed: tagFeedSubscription(),
        error: 'Could not load the tag posts: $error',
      );
    }
  }

  /// One FurAffinity feed load: new items since the last refresh,
  /// through the feed source — or the feed's error card when
  /// FurAffinity is not signed in (never a silent empty feed:
  /// a signed-out source throws, and the throw is the message).
  Future<_FeedLoad> _loadFurAffinityFeed(FeedSubscription feed) async {
    try {
      final FurAffinityFeedSource? source =
          widget.furAffinityFeedSource ?? await _cachedFaFeedSource();
      if (source == null) {
        return _FeedLoad(
          feed: feed,
          error:
              'Sign in to FurAffinity first — add your FurAffinity '
              'source/account and sign in on the website.',
        );
      }
      final List<FeedItem> items = await source.refresh(
        content: furAffinityFeedContentFromUrl(feed.url),
      );
      return _FeedLoad(feed: feed, items: items);
    } on Object catch (error) {
      // A signed-out source throws UnsupportedError ("not signed
      // in" / "needs a website session") — that message is the
      // error card, never a silent empty feed.
      if (error is UnsupportedError) {
        return _FeedLoad(
          feed: feed,
          error: error.message?.toString() ?? 'FurAffinity is not signed in.',
        );
      }
      return _FeedLoad(feed: feed, error: 'Could not load FurAffinity: $error');
    }
  }

  /// The FurAffinity feed source for the signed-in FurAffinity
  /// identity, cached by identity id (see [_faFeedSource]): the
  /// throwaway client built for a non-active identity is reused
  /// across loads instead of rebuilt. Null when no FurAffinity
  /// account is signed in — the caller shows the sign-in error
  /// instead of subscribing or loading silently.
  Future<FurAffinityFeedSource?> _cachedFaFeedSource() async {
    final Identity? identity = await furAffinityFeedIdentity(context);
    if (identity == null || !mounted) return null;
    if (_faFeedSource != null && _faFeedSourceIdentityId == identity.id) {
      return _faFeedSource;
    }
    _faFeedSource?.dispose();
    _faFeedSourceIdentityId = identity.id;
    final FurAffinityFeedSource source = await furAffinityFeedSourceForIdentity(
      context,
      identity,
    );
    _faFeedSource = source;
    return source;
  }

  @override
  void initState() {
    super.initState();
    _filter = widget.initialCategory;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The FANBOX section is its own home (follows/new/
      // recommended); it loads follows by default itself.
      if (mounted && !widget.fanboxOnly) unawaited(_load());
    });
    FeedRepository.version.addListener(_refresh);
    // A tag toggle (or a subscription add/remove in the manage
    // page) reloads the main feed too: the ON-toggle tags are
    // part of this stream (see [_loadTagFeed]).
    TagSubscriptionRepository.version.addListener(_refresh);
    // Journals edited in their detail page reload here WITHOUT
    // refetching any feed: StudioRepository.notesVersion bumps
    // only on note/journal CRUD, never on feed-mark writes (a
    // like tap must not refetch the feeds).
    StudioRepository.notesVersion.addListener(_refreshJournals);
    // A story edit, a chapter edit (touchStory bumps the
    // story's updated date) or a cast change reloads only the
    // stories of the stream — same local-only reload as
    // journals, no feed refetch.
    CharacterRepository.version.addListener(_refreshStories);
    // A mark write (like, download, edit) reloads only the
    // Saved view, when it is showing — never the feeds.
    StudioRepository.version.addListener(_refreshSavedMarks);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The drawer entry for this page: the category routes all
    // build FeedsPage, so the type lookup in setDrawerSelection
    // cannot tell them apart — select by route path instead
    // (the plain /feeds entry, /feeds/news, ...). Only the
    // visible route owns the selection (sections sit above
    // Home since the back-stack fix).
    final ModalRoute<Object?>? route = ModalRoute.of(context);
    final String? path = route?.settings.name;
    if (route != null && route.isCurrent && path != null) {
      context.read<RouterDrawerController?>()?.setDrawerSelectionPath(path);
    }
  }

  @override
  void dispose() {
    FeedRepository.version.removeListener(_refresh);
    TagSubscriptionRepository.version.removeListener(_refresh);
    StudioRepository.notesVersion.removeListener(_refreshJournals);
    CharacterRepository.version.removeListener(_refreshStories);
    StudioRepository.version.removeListener(_refreshSavedMarks);
    _faFeedSource?.dispose();
    _ownedTagSource?.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    if (widget.fanboxOnly) {
      _fanboxHomeKey.currentState?.refresh();
      return;
    }
    setState(() {
      _journalsOverride = null;
      _storiesOverride = null;
    });
    unawaited(_load());
  }

  /// Reloads ONLY the journals (local query, no network): a
  /// journal edited in its detail page resurfaces in the stream
  /// — retitled, reordered by its new updated date — without
  /// refetching any feed.
  Future<void> _refreshJournals() async {
    final List<StudioNote> journals = (await _studioRepository.allNotes())
        .where((note) => note.isJournal)
        .toList();
    if (!mounted) return;
    setState(() {
      _journalsOverride = journals;
    });
  }

  /// Reloads ONLY the saved marks (local query, no network):
  /// a download or un-download while the Saved view is open
  /// resurfaces at once — same local-only reload as journals,
  /// no feed refetch.
  void _refreshSavedMarks() {
    if (!_savedOnly || !mounted) return;
    setState(() {
      _savedMarksFuture = _studioRepository.listSavedFeedMarks();
    });
  }

  /// Reloads ONLY the stories (local query, no network): a
  /// story edited, a chapter added or a cast change resurfaces
  /// the story in the stream — retitled, reordered by its new
  /// updated date — without refetching any feed.
  Future<void> _refreshStories() async {
    final List<CharacterStory> stories = await _characterRepository
        .allStories();
    if (!mounted) return;
    setState(() {
      _storiesOverride = stories;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.embedded
          ? null
          : TransparentAppBar(
              child: DefaultAppBar(
                title: Text(widget.fanboxOnly ? 'FANBOX' : 'Feeds'),
                actions: [
                  if (widget.fanboxOnly)
                    IconButton(
                      icon: const Icon(Icons.add),
                      tooltip: context.tr('Add a FANBOX creator'),
                      onPressed: _showAddFanboxCreator,
                    ),
                  _sourceButton(),
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    tooltip: context.tr('Refresh feeds'),
                    onPressed: _refresh,
                  ),
                ],
              ),
            ),
      // The drawer is what opens the menu (and the mode switcher
      // lives in it): without it the hamburger button never shows
      // on this first route and the menu is unreachable.
      drawer: widget.embedded ? null : routerDrawerFor(context),
      body: widget.fanboxOnly
          ? FanboxHomeBody(
              key: _fanboxHomeKey,
              readerContentBuilder: widget.readerContentBuilder,
              loadSubscribedCreators: () async => [
                for (final FeedSubscription feed in await _repository.all())
                  if (fanboxFeedCreatorId(feed.url) case final String id)
                    FanboxCreator(
                      creatorId: id,
                      userId: '',
                      name:
                          (feed.title ?? '')
                              .replaceFirst('$fanboxFeedTitle @', '')
                              .trim()
                              .isEmpty
                          ? id
                          : (feed.title ?? '')
                                .replaceFirst('$fanboxFeedTitle @', '')
                                .trim(),
                      isFollowed: true,
                    ),
              ],
              onSubscribe: (url, title) async {
                final ScaffoldMessengerState messenger = ScaffoldMessenger.of(
                  context,
                );
                final String? error = await _subscribeFanboxUrl(url, title);
                messenger.showSnackBar(
                  SnackBar(content: Text(error ?? 'Subscribed: $title')),
                );
              },
            )
          : LimitedWidthLayout.builder(
              // §1116: full content width so the Cards can
              // use two columns on PC, never the 600px
              // column.
              maxWidth: double.infinity,
              builder: (context) => ListenableBuilder(
                listenable: Listenable.merge([
                  nsfwHiddenSwitch,
                  aiHiddenSwitch,
                  ContentMarks.instance.version,
                ]),
                builder: (context, _) => ValueListenableBuilder<int>(
                  valueListenable: FeedRepository.version,
                  builder: (context, _, _) => Builder(
                    builder: (context) {
                      if (_data == null && _loading) {
                        return const Center(child: HexagonalLoadingIndicator());
                      }
                      if (_data == null && _loadError != null) {
                        return IconMessage(
                          icon: Icon(Icons.warning_amber),
                          title: Text(context.tr('Failed to load the feeds')),
                        );
                      }
                      final _FeedsData data =
                          _data ?? const _FeedsData(feeds: [], loads: []);
                      // A journal or story edit since the last full load
                      // replaces only the journals/stories of the
                      // stream (see [_refreshJournals] and
                      // [_refreshStories]) — the feeds are untouched.
                      final _FeedsData effective =
                          _journalsOverride == null && _storiesOverride == null
                          ? data
                          : _FeedsData(
                              feeds: data.feeds,
                              loads: data.loads,
                              journals: _journalsOverride ?? data.journals,
                            );
                      // The empty state only shows when there is nothing
                      // at all to read — journals or stories alone are
                      // a stream too, even with no feed subscribed.
                      if (!_loading &&
                          effective.feeds.isEmpty &&
                          effective.journals.isEmpty) {
                        return _emptyState(context);
                      }
                      final List<_FeedLoad> visible = _visibleLoads(effective);
                      final List<StudioNote> visibleJournals = _visibleJournals(
                        effective,
                      );
                      final List<CharacterStory> visibleStories =
                          _visibleStories(effective);
                      // The category chips cover every kind in the
                      // stream: a feed's category, a journal's and a
                      // story's (both picked at creation).
                      final List<FeedCategory> present = {
                        ...effective.feeds.map((feed) => feed.category),
                        ...effective.journals.map(
                          (journal) => journal.category,
                        ),
                      }.toList();
                      // One merged chronological stream (not grouped by
                      // feed): the card carries the feed icon + name, so
                      // the group headers are redundant. Failed feeds
                      // still get their error card, above the stream —
                      // one dead feed must not hide the others.
                      final List<_StreamRow> merged = _mergedItems(
                        visible,
                        visibleJournals,
                        visibleStories,
                      );
                      final List<_FeedLoad> failed = visible
                          .where((load) => load.error != null)
                          .toList();
                      return ListView(
                        padding: LimitedWidthLayout.of(
                          context,
                        ).padding.add(defaultActionListPadding),
                        children: [
                          if (_loading) const LinearProgressIndicator(),
                          // Shortcuts to the saved sections (the same
                          // pages the drawer entries open): three small
                          // buttons above the stream, no clutter.
                          // §150: shortcuts as a segmented button
                          // (character style), not yellow outlined
                          // buttons. No segment stays selected:
                          // each opens its page.
                          HorizontalWheelScrollView(
                            child: SegmentedButton<String>(
                              segments: [
                                ButtonSegment(
                                  value: 'favorites',
                                  icon: Icon(Icons.favorite),
                                  label: Text(context.tr('Favorites')),
                                ),
                                ButtonSegment(
                                  value: 'history',
                                  icon: Icon(Icons.history),
                                  label: Text(context.tr('History')),
                                ),
                                ButtonSegment(
                                  value: 'saved',
                                  icon: Icon(Icons.download),
                                  label: Text(context.tr('Saved')),
                                ),
                                if (!nsfwHiddenSwitch.value)
                                  const ButtonSegment(
                                    value: 'nsfw',
                                    icon: Icon(Icons.visibility_off_outlined),
                                    label: Text('NSFW'),
                                  ),
                              ],
                              selected: const {},
                              emptySelectionAllowed: true,
                              onSelectionChanged: (selection) {
                                if (selection.isEmpty) return;
                                switch (selection.single) {
                                  case 'favorites':
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (context) =>
                                            const FeedFavoritesPage(),
                                      ),
                                    );
                                  case 'history':
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (context) =>
                                            const FeedHistoryPage(),
                                      ),
                                    );
                                  case 'saved':
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (context) =>
                                            const FeedSavedPage(),
                                      ),
                                    );
                                  case 'nsfw':
                                    openNsfwSection(context, 'Feeds');
                                }
                              },
                            ),
                          ),
                          const SizedBox(height: 8),
                          // The Saved chip is always present (it is a
                          // view, not a category): the chips row shows
                          // even with a single category.
                          _filterChips(present),
                          if (_savedOnly)
                            _savedStream()
                          else ...[
                            for (final _FeedLoad load in failed)
                              _errorCard(load),
                            if (!_loading && merged.isEmpty && failed.isEmpty)
                              Card(
                                child: ListTile(
                                  leading: Icon(Icons.inbox),
                                  title: Text(context.tr('No items yet')),
                                  subtitle: Text(
                                    context.tr(
                                      'These feeds published nothing the app could read.',
                                    ),
                                  ),
                                ),
                              )
                            else
                              // §1116: two Card columns on
                              // PC/wide, one on phone.
                              FeedCardColumns(
                                cards: [
                                  for (final _StreamRow row in merged)
                                    if (row.journal != null)
                                      // A journal row renders with its
                                      // journal card — the same card the
                                      // Journal page and the Favorites
                                      // page use, with its own like
                                      // heart and "+" quick-save.
                                      // Tapping it opens the journal
                                      // detail (the card's default tap).
                                      JournalEntryCard(
                                        key: ValueKey(
                                          'journal:${row.journal!.id}',
                                        ),
                                        note: row.journal!,
                                      )
                                    else if (row.story != null)
                                      // A story row renders with its
                                      // story card — the same card the
                                      // Stories list uses. Tapping it
                                      // opens the story detail (the
                                      // card's default tap).
                                      StoryCard(
                                        key: ValueKey('story:${row.story!.id}'),
                                        story: row.story!,
                                      )
                                    else
                                      FeedItemCard(
                                        key: ValueKey(row.item!.link),
                                        item: row.item!,
                                        readerContentBuilder:
                                            widget.readerContentBuilder,
                                      ),
                                ],
                              ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
    );
  }

  /// The loads the stream shows: the category chips narrow by
  /// the feed's category, the source selector narrows by feed —
  /// both filters apply (AND), so picking a source and a
  /// category shows only that source's items in that category.
  /// A source whose feed was removed since the page opened
  /// falls back to All instead of showing an empty stream.
  /// Journals and stories are NOT filtered here — each carries
  /// its own category, filtered in [_visibleJournals] and
  /// [_visibleStories].
  List<_FeedLoad> _visibleLoads(_FeedsData data) {
    FeedSourceFilter source = _source;
    if (source.kind == FeedSourceKind.feed &&
        !data.feeds.any((feed) => feed.url == source.feed?.url)) {
      source = const FeedSourceFilter.all();
    }
    return data.loads
        .where(
          (load) =>
              (_filter == null || load.feed.category == _filter) &&
              source.matches(load.feed),
        )
        .toList();
  }

  /// The journal entries the stream shows: all of them for All
  /// and for the journals source, none for a single-feed source
  /// (picking one feed shows only that feed's items) and none
  /// for the stories source.
  ///
  /// Journals carry their own feed category since build 2
  /// (picked when the journal is created), so the category
  /// chips apply to them like to feeds: a chip hides the
  /// journals filed under another category. (Round 25 had
  /// journals ignore the filter — they had no category then.)
  List<StudioNote> _visibleJournals(_FeedsData data) {
    if (_source.kind == FeedSourceKind.feed ||
        _source.kind == FeedSourceKind.stories) {
      return const [];
    }
    // §485: an NSFW journal leaves the Feeds stream while
    // the NSFW switch is off, like NSFW feed items do.
    return data.journals
        .where(
          (journal) =>
              (_filter == null || journal.category == _filter) &&
              !(nsfwHiddenSwitch.value &&
                  (ContentMarks.instance.isElementNsfw(
                        'journal:${journal.id}',
                      ) ||
                      ContentMarks.instance.isElementNsfw(
                        'note:${journal.id}',
                      ))),
        )
        .toList();
  }

  /// The stories the stream shows: all of them for All and for
  /// the stories source, none for a single-feed source and none
  /// for the journals source. The category chips apply through
  /// the story's own category (picked when it is created) —
  /// same rule as [_visibleJournals].
  List<CharacterStory> _visibleStories(_FeedsData data) => const [];

  /// All items of [loads] plus [journals] and [stories] in
  /// one list, newest first — one chronological stream, not
  /// grouped by source.
  ///
  /// ORDERING RULE (round 25, extended in build 2): feed items
  /// sort by their published date, journals and stories by
  /// their updated date (the same timestamp the Journal and
  /// Stories pages sort by — an edited journal or story
  /// resurfaces); the kinds merge into one chronological
  /// stream, newest first. Undated feed items keep feed order,
  /// after the dated ones — the same rule the parser sorts each
  /// feed by. FurAffinity items carry the date encoded in their
  /// thumbnail URL; one without it orders by submission id desc
  /// (see the sort below) instead of sinking under older items. A journal
  /// or story always carries an updated date (rows written before
  /// schema v22 read the epoch), so they always take part in the
  /// dated ordering. A story edit, a chapter edit and a cast
  /// change all bump the story's updated date (see `touchStory`),
  /// so a new chapter resurfaces its story.
  List<_StreamRow> _mergedItems(
    List<_FeedLoad> loads,
    List<StudioNote> journals,
    List<CharacterStory> stories,
  ) {
    final List<_StreamRow> merged = [
      for (final _FeedLoad load in loads)
        for (final FeedItem item in load.items)
          // Temporary NSFW-off filter: NSFW-flagged feed items
          // leave the stream while the switch is off and come
          // back when it is on; subscriptions are untouched.
          // Same for the AI-off tag blacklist (task 9), so a
          // DeviantArt/Bluesky feed item tagged AI leaves too.
          if (!(nsfwHiddenSwitch.value &&
                  (item.nsfw ||
                      load.feed.nsfw ||
                      ContentMarks.instance.isElementNsfw(
                        'feed:${item.link}',
                      ) ||
                      ContentMarks.instance.postMarked(
                        host: Uri.tryParse(item.link)?.host ?? '',
                        tags: item.tags,
                        artist: null,
                        ai: false,
                      ))) &&
              !(aiHiddenSwitch.value &&
                  (hasAiTag(item.tags) ||
                      ContentMarks.instance.postMarked(
                        host: Uri.tryParse(item.link)?.host ?? '',
                        tags: item.tags,
                        artist: null,
                        ai: true,
                      ))))
            (item: item, feed: load.feed, journal: null, story: null),
      for (final StudioNote journal in journals)
        (item: null, feed: null, journal: journal, story: null),
      for (final CharacterStory story in stories)
        (item: null, feed: null, journal: null, story: story),
    ];
    final List<int> mergedOrder = List.generate(merged.length, (i) => i);
    mergedOrder.sort((ia, ib) {
      final a = merged[ia];
      final b = merged[ib];
      final DateTime? da =
          a.item?.published ??
          a.item?.discoveredAt ??
          a.journal?.updatedAt ??
          a.story?.updatedAt;
      final DateTime? db =
          b.item?.published ??
          b.item?.discoveredAt ??
          b.journal?.updatedAt ??
          b.story?.updatedAt;
      if (da == null && db == null) {
        // Undated items keep feed order — except FurAffinity
        // items whose thumbnail carried no date: order those by
        // submission id desc, newest first, so a fresh
        // submission does not sit under an older one just
        // because the source returned it later (see
        // [furAffinitySubmissionIdFromLink]).
        final int? ida = a.item == null
            ? null
            : furAffinitySubmissionIdFromLink(a.item!.link);
        final int? idb = b.item == null
            ? null
            : furAffinitySubmissionIdFromLink(b.item!.link);
        if (ida != null && idb != null && ida != idb) {
          return idb.compareTo(ida);
        }
        return ia.compareTo(ib);
      }
      if (da == null) return 1;
      if (db == null) return -1;
      final int byDate = db.compareTo(da);
      return byDate != 0 ? byDate : ia.compareTo(ib);
    });
    return [for (final int i in mergedOrder) merged[i]];
  }

  /// Task 12 status dot for one feed source, from its last
  /// load outcome in [_data] (amber until it first lands).
  IdentityStatus _feedStatus(String url) {
    for (final _FeedLoad load in _data?.loads ?? const <_FeedLoad>[]) {
      if (load.feed.url == url) {
        return feedSourceStatus(loaded: true, error: load.error);
      }
    }
    return feedSourceStatus(loaded: false, error: null);
  }

  /// The All-feeds dot: red when any source failed, green
  /// when at least one answered and none failed, amber
  /// before anything loaded.
  IdentityStatus get _allFeedsStatus {
    final List<_FeedLoad> loads = _data?.loads ?? const [];
    if (loads.isEmpty) {
      return feedSourceStatus(loaded: false, error: null);
    }
    return feedSourceStatus(
      loaded: true,
      error: loads.any((load) => load.error != null) ? 'error' : null,
    );
  }

  /// The source selector button in the app bar, like the
  /// gallery's source switcher button: the current source's
  /// favicon with a chevron (the RSS icon for All, a book for
  /// Journals, a book with lines for Stories). Opens the source
  /// sheet ([_showSourceSheet]).
  Widget _sourceButton() {
    final FeedSourceFilter source = _source;
    final String? feedUrl = source.feed?.url;
    return DropdownZoneButton(
      onTap: () => _showSourceSheet(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (source.kind == FeedSourceKind.journals)
            const Icon(Icons.book, size: 26)
          else if (source.kind == FeedSourceKind.stories)
            const Icon(Icons.menu_book, size: 26)
          else
            IdentityStatusBadge(
              status: source.isAll
                  ? _allFeedsStatus
                  : _feedStatus(feedUrl ?? ''),
              child: FeedSourceIcon(feedUrl: feedUrl, size: 26),
            ),
          const SizedBox(width: 2),
          const Dimmed(child: Icon(Icons.keyboard_arrow_down, size: 18)),
        ],
      ),
    );
  }

  /// The source sheet: All + each subscribed feed + Journals +
  /// Stories, with the current source checked. Picking one
  /// filters the stream to that source (the category chips
  /// keep applying on top, through each item's own category).
  /// Built from [FeedSourceFilter.availableSources].
  Future<void> _showSourceSheet() async {
    final List<FeedSubscription> feeds = [
      for (final FeedSubscription feed in await _repository.all())
        if (!widget.fanboxOnly || isFanboxFeedUrl(feed.url)) feed,
    ];
    // The virtual tag-posts feed is not a persisted feed, so it
    // never appears above — offer it here when any tag has its
    // toggle ON, so the stream can be filtered to tag posts
    // (it is already part of the loaded stream, see [_load]).
    if (!widget.fanboxOnly && await _tagSource.hasAddToFeedTags()) {
      feeds.add(tagFeedSubscription());
    }
    feeds.sort(
      (a, b) =>
          a.displayTitle.toLowerCase().compareTo(b.displayTitle.toLowerCase()),
    );
    if (!mounted) return;
    final FeedSourceFilter? picked =
        await showModalBottomSheet<FeedSourceFilter>(
          context: context,
          showDragHandle: true,
          builder: (sheetContext) => SourceMenuSheet(
            title: context.tr('Feed source'),
            children: [
              const GlobalContentSwitches(showCustomHosts: false),
              const Divider(),
              for (final FeedSourceFilter source
                  in FeedSourceFilter.availableSources(
                    feeds,
                    includeJournals: !widget.fanboxOnly,
                  ))
                SourceMenuTile(
                  leading: source.kind == FeedSourceKind.journals
                      ? const Icon(Icons.book, size: 32)
                      : source.kind == FeedSourceKind.stories
                      ? const Icon(Icons.menu_book, size: 32)
                      : IdentityStatusBadge(
                          status: source.isAll
                              ? _allFeedsStatus
                              : _feedStatus(source.feed?.url ?? ''),
                          child: FeedSourceIcon(
                            feedUrl: source.feed?.url,
                            size: 32,
                          ),
                        ),
                  title: source.isAll
                      ? 'All feeds'
                      : source.kind == FeedSourceKind.journals
                      ? 'Journals'
                      : source.kind == FeedSourceKind.stories
                      ? 'Stories / Fanfics'
                      : source.feed?.displayTitle ?? source.feed?.url ?? '',
                  subtitle: source.isAll
                      ? null
                      : source.kind == FeedSourceKind.journals
                      ? 'Your journal entries'
                      : source.kind == FeedSourceKind.stories
                      ? 'Your stories and fan fics'
                      : source.feed?.category.label ?? '',
                  selected: source == _source,
                  onTap: () => Navigator.of(sheetContext).pop(source),
                ),
              const Divider(),
              SourceMenuTile(
                leading: const Icon(Icons.add, size: 32),
                title: context.tr('Add source'),
                subtitle: widget.fanboxOnly
                    ? 'Add a FANBOX creator'
                    : 'Add a feed source',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  if (widget.fanboxOnly) {
                    _showAddFanboxCreator();
                  } else {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        fullscreenDialog: true,
                        builder: (context) =>
                            const FeedsManagePage(autoAdd: true),
                      ),
                    );
                  }
                },
              ),
              if (!widget.fanboxOnly)
                SourceMenuTile(
                  leading: const Icon(Icons.telegram, size: 32),
                  title: context.tr('Telegram channels'),
                  subtitle: context.tr('Pick, add or remove Telegram channels'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _showTelegramSheet();
                  },
                ),
              SourceMenuTile(
                leading: const Icon(Icons.rss_feed, size: 32),
                title: context.tr('Manage Feeds'),
                subtitle: context.tr('Edit or remove feed sources'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      fullscreenDialog: true,
                      builder: (context) => const FeedsManagePage(),
                    ),
                  );
                },
              ),
            ],
          ),
        );
    if (picked != null && mounted) {
      setState(() => _source = picked);
    }
  }

  Future<void> _showTelegramSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => _TelegramChannelsSheet(
        repository: _repository,
        client: _client,
        onPick: (feed) {
          if (mounted) {
            setState(() => _source = FeedSourceFilter.feed(feed));
          }
        },
      ),
    );
  }

  /// Adds one FANBOX creator to the FANBOX section: the same
  /// per-profile subscription the Add-a-feed FANBOX card
  /// creates (URL, `@creator` or bare creatorId), without
  /// leaving the section. The repository version bump
  /// refreshes this page's stream.
  Future<void> _showAddFanboxCreator() async {
    final TextEditingController controller = TextEditingController();
    String? error;
    final bool? added = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(context.tr('Add a FANBOX creator')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr(
                  'FANBOX is per profile: enter a creator URL (fanbox.cc/@creator), @creator or creatorId. Their public posts join this section; supporters-only posts show only their public title and cover.',
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Creator URL, @creator or creatorId',
                ),
                onSubmitted: (_) async {
                  error = await _subscribeFanboxCreator(controller.text);
                  if (error == null) {
                    if (dialogContext.mounted) {
                      Navigator.of(dialogContext).pop(true);
                    }
                  } else {
                    setDialogState(() {});
                  }
                },
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.home),
                    label: Text(context.tr('Home (followed)')),
                    onPressed: () async {
                      error = await _subscribeFanboxUrl(
                        fanboxHomeFeedUrl,
                        '$fanboxFeedTitle home',
                      );
                      if (error == null && dialogContext.mounted) {
                        Navigator.of(dialogContext).pop(true);
                      } else {
                        setDialogState(() {});
                      }
                    },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.people),
                    label: Text(context.tr('My followed creators')),
                    onPressed: () async {
                      error = await _importFanboxFollowing();
                      if (error == null && dialogContext.mounted) {
                        Navigator.of(dialogContext).pop(true);
                      } else {
                        setDialogState(() {});
                      }
                    },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.search),
                    label: Text(context.tr('Search Creators and tags')),
                    onPressed: () async {
                      final String? picked = await showFanboxSearch(
                        dialogContext,
                        initialQuery: controller.text,
                      );
                      if (picked == null) return;
                      error = await _subscribeFanboxUrl(
                        picked,
                        fanboxFeedTag(picked) != null
                            ? '$fanboxFeedTitle #${fanboxFeedTag(picked)}'
                            : '$fanboxFeedTitle @${fanboxFeedCreatorId(picked)}',
                      );
                      if (error == null && dialogContext.mounted) {
                        Navigator.of(dialogContext).pop(true);
                      } else {
                        setDialogState(() {});
                      }
                    },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.person),
                    label: Text(context.tr('View profile')),
                    onPressed: () {
                      final String? url = fanboxCreatorFeedUrlFromInput(
                        controller.text,
                      );
                      final String? creatorId = url == null
                          ? null
                          : fanboxFeedCreatorId(url);
                      if (creatorId == null) {
                        error = 'Enter a creator to view their profile.';
                        setDialogState(() {});
                        return;
                      }
                      Navigator.of(dialogContext).push(
                        MaterialPageRoute(
                          builder: (_) => FanboxCreatorPage(
                            creatorId: creatorId,
                            onSubscribe: (u, t) async {
                              await _subscribeFanboxUrl(u, t);
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(
                  error!,
                  style: TextStyle(
                    color: Theme.of(dialogContext).colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () async {
                error = await _subscribeFanboxCreator(controller.text);
                if (error == null) {
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop(true);
                  }
                } else {
                  setDialogState(() {});
                }
              },
              child: Text(context.tr('Add')),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (added == true && mounted) _refresh();
  }

  /// Subscribes the FANBOX creator [input] names; returns the
  /// readable error, or null once subscribed.
  Future<String?> _subscribeFanboxCreator(String input) async {
    // BOOTH is a Gallery source (Okami 2026-12-11), not a
    // FANBOX feed: a shop link here only points there.
    if (parseBoothLink(input) != null) {
      return 'BOOTH is in Gallery now: add BOOTH in Gallery '
          'sources and search user:<shop> for this creator\'s '
          'Shop items.';
    }
    final String? url = fanboxCreatorFeedUrlFromInput(input);
    if (url == null) {
      return 'Enter a FANBOX creator URL (fanbox.cc/@creator), '
          '@creator or creatorId, or use Search Creators and tags.';
    }
    return _subscribeFanboxUrl(
      url,
      url == fanboxHomeFeedUrl
          ? '$fanboxFeedTitle home'
          : '$fanboxFeedTitle @${fanboxFeedCreatorId(url)}',
    );
  }

  /// Imports the creators already followed on FANBOX
  /// (`creator.listFollowing`) plus the followed home as
  /// subscriptions; returns the readable error or null.
  /// Already-subscribed creators are skipped, never duplicated.
  Future<String?> _importFanboxFollowing() async {
    try {
      final List<FanboxCreator> following = await fetchFanboxFollowing(
        headers: await fanboxSessionHeaders(context),
      );
      for (final FanboxCreator c in following) {
        final String url = fanboxCreatorFeedUrl(c.creatorId);
        if (!await _repository.hasUrl(url)) {
          await _repository.insert(
            FeedSubscription(
              url: url,
              title: '$fanboxFeedTitle @${c.creatorId}',
            ),
          );
        }
      }
      if (!await _repository.hasUrl(fanboxHomeFeedUrl)) {
        await _repository.insert(
          FeedSubscription(
            url: fanboxHomeFeedUrl,
            title: '$fanboxFeedTitle home',
          ),
        );
      }
      return null;
    } on Object catch (e) {
      return '$e';
    }
  }

  Future<String?> _subscribeFanboxUrl(String url, String title) async {
    if (await _repository.hasUrl(url)) {
      return 'Already subscribed.';
    }
    await _repository.insert(FeedSubscription(url: url, title: title));
    return null;
  }

  Widget _emptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              widget.fanboxOnly ? Icons.volunteer_activism : Icons.rss_feed,
              size: 48,
            ),
            const SizedBox(height: 16),
            Text(
              widget.fanboxOnly ? 'No FANBOX creators yet' : 'No feeds yet',
              style: const TextStyle(fontSize: 20),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              widget.fanboxOnly
                  ? 'Creators you follow on FANBOX appear here '
                        'once you connect the FANBOX website '
                        'session (its own link in Edit account: '
                        'sign in on FANBOX itself with the same '
                        'Pixiv account). You can also search, follow '
                        'and add creators by URL, @creator or '
                        'creatorId.'
                  : 'Subscribe to a news site, a YouTube channel, a '
                        'podcast or any RSS, Atom or JSON feed — a feed URL '
                        'from RSS-Bridge (rss-bridge.org) works too. New '
                        'items from your feeds will show up here.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: widget.fanboxOnly
                  ? _showAddFanboxCreator
                  : () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => const FeedsManagePage(),
                      ),
                    ),
              icon: const Icon(Icons.add),
              label: Text(
                widget.fanboxOnly ? 'Add a FANBOX creator' : 'Add a feed',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChips(List<FeedCategory> present) {
    // §150: feed categories segmented like character columns,
    // on their own line below the shortcuts.
    final List<FeedCategory> categories = <FeedCategory>[
      ...FeedCategory.values.where(present.contains),
      ...present.where((category) => category.isCustom),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CategorySegmentedButton<String>(
        segments: [
          (value: 'all', label: context.tr('All'), icon: Icons.select_all),
          for (final FeedCategory category in categories)
            (
              value: 'cat:${category.name}',
              label: category.label,
              icon: _feedCategoryIcon(category),
            ),
          (value: 'saved', label: context.tr('Saved'), icon: Icons.download),
        ],
        selected: _savedOnly
            ? 'saved'
            : _filter == null
            ? 'all'
            : 'cat:${_filter!.name}',
        onChanged: (value) => setState(() {
          if (value == 'saved') {
            if (!_savedOnly) {
              _savedOnly = true;
              _filter = null;
              _savedMarksFuture = _studioRepository.listSavedFeedMarks();
            }
          } else if (value == 'all') {
            _filter = null;
            _savedOnly = false;
          } else {
            _filter = categories.firstWhere(
              (category) => 'cat:${category.name}' == value,
            );
            _savedOnly = false;
          }
        }),
      ),
    );
  }

  /// The Saved view: the downloaded items as cards built from
  /// their snapshots, newest download first — the same cards
  /// the Saved page shows ([FeedMarkCard]), so a saved wiki
  /// article opens in the wiki reader from its stored blocks
  /// and a saved feed item in the feed reader from its stored
  /// body.
  Widget _savedStream() {
    final Future<List<FeedMark>> future =
        _savedMarksFuture ?? _studioRepository.listSavedFeedMarks();
    return FutureBuilder<List<FeedMark>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: HexagonalLoadingIndicator());
        }
        final List<FeedMark> marks = (snapshot.data ?? const [])
            .where((mark) => !(nsfwHiddenSwitch.value && mark.nsfw))
            .toList();
        if (marks.isEmpty) {
          return Card(
            child: ListTile(
              leading: Icon(Icons.download),
              title: Text(context.tr('Nothing downloaded yet')),
              subtitle: Text(
                context.tr(
                  'Use Download in the "+" menu on a feed card or a wiki article to read it offline.',
                ),
              ),
            ),
          );
        }
        // §1116: same two Card columns as the stream.
        return FeedCardColumns(
          cards: [for (final FeedMark mark in marks) FeedMarkCard(mark: mark)],
        );
      },
    );
  }

  Widget _errorCard(_FeedLoad load) {
    final String error = load.error ?? 'Unknown error';
    final String lower = error.toLowerCase();
    final bool sessionError =
        lower.contains('session') ||
        lower.contains('sign in') ||
        lower.contains('log in') ||
        lower.contains('signed in');
    final bool customHostsEnabled = context
        .read<Settings>()
        .customHostsEnabled
        .value;
    final String cleanError = error.startsWith('FormatException: ')
        ? error.substring('FormatException: '.length)
        : error;
    final String shownError =
        load.feed.url == tailspaceFeedUrl && !customHostsEnabled
        ? '$cleanError Enable custom hosts in Sources first.'
        : cleanError;
    final bool fanboxSessionError =
        sessionError && isFanboxFeedUrl(load.feed.url);
    final bool pixivSessionError =
        sessionError && pixivFeedVariantForUrl(load.feed.url) != null;
    final String? initialSource = load.feed.url == tailspaceFeedUrl
        ? 'tailspace'
        : isFurAffinityFeedUrl(load.feed.url)
        ? 'furaffinity'
        : soFurryFeedVariantForUrl(load.feed.url) != null
        ? 'sofurry:${soFurryFeedVariantForUrl(load.feed.url)!.id}'
        : fListGroupsFeedPageUrl(load.feed.url) != null
        ? 'flist-groups'
        : isNewgroundsUserFeedUrl(load.feed.url)
        ? 'recommended:${load.feed.url}'
        : null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.warning_amber),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Could not load ${load.feed.displayTitle}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip: context.tr('Retry'),
                  onPressed: _refresh,
                ),
              ],
            ),
            Text(shownError),
            if (sessionError) ...[
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () => _addSessionSource(load, initialSource),
                icon: const Icon(Icons.add),
                label: Text(
                  fanboxSessionError
                      ? 'Reconnect FANBOX session'
                      : pixivSessionError
                      ? 'Reconnect Pixiv session'
                      : 'Add source',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showAddDialog({String? initialSource}) async {
    final bool? added = await showDialog<bool>(
      context: context,
      builder: (context) => _AddFeedDialog(
        repository: _repository,
        client: _client,
        initialSource: initialSource,
      ),
    );
    if (added == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('Feed added'))));
    }
  }

  void _addSessionSource(_FeedLoad load, String? initialSource) {
    // FANBOX has its own website-session link (Okami
    // 2026-12-11): open the FANBOX capture itself, never
    // the Pixiv one. Same account, distinct session.
    if (isFanboxFeedUrl(load.feed.url)) {
      () async {
        await reconnectFanboxSession(context);
        if (mounted) _refresh();
      }();
      return;
    }
    if (pixivFeedVariantForUrl(load.feed.url) != null) {
      () async {
        await reconnectPixivSession(context);
        if (mounted) _refresh();
      }();
      return;
    }
    if (load.feed.url == tailspaceFeedUrl) {
      if (!context.read<Settings>().customHostsEnabled.value) {
        showIdentitySwitcherSheet(context);
        return;
      }
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) =>
              const IdentityPage(initialHost: 'https://tailspace.com'),
        ),
      );
      return;
    }
    final String? host = soFurryFeedVariantForUrl(load.feed.url) != null
        ? 'https://sofurry.com'
        : isFurAffinityFeedUrl(load.feed.url)
        ? 'https://furaffinity.net'
        : fListGroupsFeedPageUrl(load.feed.url) != null
        ? 'https://www.f-list.net'
        : isNewgroundsUserFeedUrl(load.feed.url)
        ? 'https://www.newgrounds.com'
        : null;
    if (host != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => IdentityPage(initialHost: host),
        ),
      );
      return;
    }
    _showAddDialog(initialSource: initialSource);
  }
}

/// A feed's icon: the subscribed feed's favicon (the site's own
/// `/favicon.ico`, the same approach as Useful Pages — see
/// [usefulPageFaviconUrl]), with the RSS icon as fallback when
/// the feed has no reachable favicon. [feedUrl] is the feed's
/// URL (or an item link — the origin is what matters); null
/// means "All feeds" and always shows the RSS icon.
/// §433 FANBOX creator subscription icon: the user's profile
/// image (`user.iconUrl` via creator.get), cached per creator;
/// person icon while loading / on failure.
class FanboxSubscriptionIcon extends StatefulWidget {
  const FanboxSubscriptionIcon({
    super.key,
    required this.creatorId,
    this.size = 40,
  });

  final String creatorId;
  final double size;

  static final Map<String, Future<String?>> _cache = {};

  @override
  State<FanboxSubscriptionIcon> createState() => _FanboxSubscriptionIconState();
}

class _FanboxSubscriptionIconState extends State<FanboxSubscriptionIcon> {
  late Future<String?> _icon;

  @override
  void initState() {
    super.initState();
    _icon = FanboxSubscriptionIcon._cache.putIfAbsent(
      widget.creatorId,
      () async {
        try {
          final FanboxCreator creator = await fetchFanboxCreator(
            widget.creatorId,
            headers: await fanboxSessionHeaders(context),
          );
          return creator.iconUrl;
        } on Object catch (_) {
          return null;
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: _icon,
      builder: (context, snapshot) {
        final String? url = snapshot.data;
        if (url == null || url.isEmpty) {
          return Icon(Icons.person, size: widget.size);
        }
        return ClipOval(
          child: Image.network(
            url,
            width: widget.size,
            height: widget.size,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Icon(Icons.person, size: widget.size),
          ),
        );
      },
    );
  }
}

class FeedSourceIcon extends StatelessWidget {
  const FeedSourceIcon({super.key, required this.feedUrl, this.size = 20});

  final String? feedUrl;

  final double size;

  @override
  Widget build(BuildContext context) {
    if (feedUrl == null) return Icon(Icons.rss_feed, size: size);
    // §433 a FANBOX creator subscription shows the user's
    // profile image, not the site favicon.
    if (fanboxFeedCreatorId(feedUrl!) case final String creatorId) {
      return FanboxSubscriptionIcon(creatorId: creatorId, size: size);
    }
    return SiteLinkFavicon(
      url: knownFeedIconUrl(feedUrl!) ?? feedUrl!,
      size: size,
      fallbackIcon: Icons.rss_feed,
    );
  }
}

/// The studio repository for the feed-mark buttons, when the
/// widget tree provides one ([AppStorage]). Null in a bare
/// context (e.g. a reader test without the provider) — the
/// like/quick-save buttons hide instead of crashing.
StudioRepository? _maybeStudioRepository(BuildContext context) {
  try {
    return StudioRepository(database: context.read<AppStorage>().sqlite);
  } on Object catch (_) {
    return null;
  }
}

/// Loads one item's [FeedMark] and refreshes it whenever the
/// studio store changes, so the like, the quick-save flags, the
/// manual tags and the note stay current on the card. The state
/// using this mixin must be keyed by the item link (see
/// [FeedItemCard]) so a reused state never shows another
/// item's mark.
mixin _FeedMarkWatcher<T extends StatefulWidget> on State<T> {
  StudioRepository? studio;

  FeedMark? mark;

  bool _watching = false;

  String? _lastMarkKey;

  /// The mark key of the item this state shows (its link URL).
  String get markKey;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    studio ??= _maybeStudioRepository(context);
    if (studio != null && !_watching) {
      _watching = true;
      StudioRepository.version.addListener(_reloadMark);
    }
    if (_lastMarkKey != markKey) {
      _lastMarkKey = markKey;
      mark = null;
      _reloadMark();
    }
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_lastMarkKey != markKey) {
      _lastMarkKey = markKey;
      mark = null;
      _reloadMark();
    }
  }

  @override
  void dispose() {
    if (_watching) {
      StudioRepository.version.removeListener(_reloadMark);
    }
    super.dispose();
  }

  void _reloadMark() {
    unawaited(_loadMark());
  }

  Future<void> _loadMark() async {
    final String key = markKey;
    final FeedMark? loaded = await studio?.getFeedMark(key);
    if (mounted && key == markKey) {
      setState(() => mark = loaded);
    }
  }
}

/// §1116: Feeds Cards in two columns on PC/wide windows
/// (Okami 2026-12-27: «En pc las feeds deben mostrar 2
/// colunbas de cards para que se aproveche el espacio»),
/// one column on phone/narrow. Cards keep their own
/// variable height (tags, summary), so the columns are
/// alternating stacks — even cards left, odd cards right,
/// chronological order zigzags — never a fixed-height
/// grid that would crop or stretch a Card. Shared by the
/// Feeds stream, its Saved view, the saved sections
/// (Favorites/History/Saved/Watch Later) and Feeds
/// search, so every Feeds Card surface matches.
class FeedCardColumns extends StatelessWidget {
  const FeedCardColumns({super.key, required this.cards});

  final List<Widget> cards;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 900 || cards.length < 2) {
          return Column(children: cards);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                children: [for (int i = 0; i < cards.length; i += 2) cards[i]],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                children: [for (int i = 1; i < cards.length; i += 2) cards[i]],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// One feed item as a Card (round 25 — replaces the old grid
/// tiles and list rows; feed items are Cards, never a list):
///
/// - Header: the item's first image ([FeedItem.imageUrl] —
///   the parser already falls back to the first `<img>` in the
///   content, so no header when the feed provides no image).
/// - The feed's icon + name, date and kind.
/// - The FULL title (no truncation).
/// - A small preview of the text (the plain-text summary).
/// - Content tags: the feed's original tags AND the manually
///   added ones, visually distinguishable — manual tags carry
///   a pencil avatar.
/// - A note (from the Edit dialog) at the BOTTOM of the card.
/// - The like heart and the "+" quick-save ([FeedItemActions])
///   on the right of the body.
///
/// Tapping the card opens the in-app reader. The state is keyed
/// by the item link — always construct with
/// `key: ValueKey(item.link)` so a reused card never shows
/// another item's mark.
class FeedItemCard extends StatefulWidget {
  const FeedItemCard({
    super.key,
    required this.item,
    this.readerContentBuilder,
    this.resolveLink,
  });

  final FeedItem item;

  /// Test seam, forwarded to [FeedReaderPage].
  final Widget Function(BuildContext context, FeedItem item)?
  readerContentBuilder;

  /// Test seam: resolves a gallery post link instead of the live
  /// [resolvePublicationLink]. Production passes nothing.
  final Future<PublicationLinkResolution> Function(
    String link, {
    String? furAffinityCookie,
    String? tailspaceCookie,
  })?
  resolveLink;

  @override
  State<FeedItemCard> createState() => _FeedItemCardState();
}

class _FeedItemCardState extends State<FeedItemCard> with _FeedMarkWatcher {
  @override
  String get markKey => widget.item.link;

  /// §670: a tap that resolves before navigating (FurAffinity,
  /// FANBOX, any post link) shows this on the card at once and
  /// ignores repeat taps — never a silent card that looks dead
  /// while the source answers (Okami 2026-12-17, FA cards).
  bool _opening = false;

  /// Opens the item: a gallery post link (a tag-post item, a
  /// FurAffinity feed item, or any feed item linking a post)
  /// resolves to the in-app gallery detail instead of the
  /// article reader — the standing post-link rule, resolved the
  /// same way the References grid resolves its links. A link
  /// that is not a publication link falls back to the reader,
  /// which loads the URL itself — never a silent tap. A
  /// Tailspace post/comic link never falls back to that
  /// embedded browser: it resolves with the stored session
  /// like Gallery, and a failure is shown, not webviewed
  /// (phone evidence 2026-12-11). FurAffinity is the same: it
  /// opens through the signed-in identity's Gallery client
  /// (full cookie jar, gate and clearance handling — the plain
  /// link resolver only carried `a`+`b` and its failure fell
  /// back to the embedded browser, phone evidence 2026-12-11),
  /// and a failure is shown, never webviewed.
  /// The client for the saved identity on [host] when it is not
  /// the active one: cross-source detail/children/pool resolve
  /// with the post's own identity (e.g. Tailspace, FurAffinity),
  /// not the currently selected source. Null when the active
  /// client already is that identity or none is saved (the
  /// detail still renders the resolved post).
  Future<Client?> _clientOverrideForHost(String host) async {
    try {
      final IdentityClient identities = context.read<IdentityClient>();
      final List<Identity> all = await identities.all();
      Identity? match;
      for (final Identity e in all) {
        final String h = Uri.tryParse(e.host)?.host ?? e.host;
        final String bare = h.startsWith('www.') ? h.substring(4) : h;
        if (bare != host) continue;
        if (match == null || (e.username != null && match.username == null)) {
          match = e;
        }
      }
      if (!mounted) return null;
      if (match != null && match.id != context.read<Client?>()?.identity.id) {
        return context.read<ClientFactory>().create(
          ClientConfig(
            identity: match,
            traits: context.read<TraitsClient>().notifier,
            storage: context.read<AppStorage>(),
          ),
        );
      }
    } on Object {
      // No saved identity: detail still renders resolved.
    }
    return null;
  }

  Future<void> _openReader() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      await _openReaderInner();
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _openReaderInner() async {
    final FeedItem item = widget.item;
    // §541: PDF/YouTube/video feed items open in the
    // embedded viewer, not the reader WebView.
    if (await openFeedItemEmbeddedViewer(context, item)) return;
    if (!mounted) return;
    // A Tailspace comic update shows one new page but links
    // the whole comic: let the user choose that exact page
    // post or the comic pool instead of silently opening the
    // parent post (a different image).
    bool openPool = false;
    if (tailspaceComicPageHash(item.link) != null) {
      final String? choice = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.image_outlined),
                title: Text(context.tr('Open post')),
                subtitle: Text(context.tr('The updated page shown here')),
                onTap: () => Navigator.of(sheetContext).pop('post'),
              ),
              ListTile(
                leading: const Icon(Icons.auto_stories_outlined),
                title: Text(context.tr('Open pool')),
                subtitle: Text(item.title),
                onTap: () => Navigator.of(sheetContext).pop('pool'),
              ),
            ],
          ),
        ),
      );
      if (choice == null || !mounted) return;
      openPool = choice == 'pool';
    }
    final String openLink = openPool
        ? tailspaceComicLinkWithoutPage(item.link)
        : item.link;
    final String? fanboxPostId = fanboxPostIdFromLink(openLink);
    if (fanboxPostId != null) {
      // FANBOX post: post.info body in the reader (paywall
      // respected), never the embedded browser.
      try {
        final FeedItem full = await fetchFanboxPost(
          fanboxPostId,
          headers: mounted ? await fanboxSessionHeaders(context) : null,
        );
        if (!mounted) return;
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => FeedReaderPage(
              item: full,
              contentBuilder: widget.readerContentBuilder,
            ),
          ),
        );
      } on Object catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('$error')));
        }
      }
      return;
    }
    final int? furAffinityId = furAffinitySubmissionIdFromLink(openLink);
    if (furAffinityId != null && widget.resolveLink == null) {
      // §670: open the Gallery detail NOW through the exact
      // signed-in FurAffinity account (cookies a+b/cf_clearance
      // ride its client; /view/<id>/, never /posts/<id>). The
      // old path awaited the full submission fetch behind the
      // card with no indicator, so a slow/challenged FA read
      // looked like the card did not open at all (Okami
      // 2026-12-17, honovy/rumok Article cards). The loading
      // page fetches the full post, shows skeleton from the
      // seeded partial, and surfaces failure with Retry —
      // like/unlike and bookmark there act on FA itself.
      final Client? exact = await exactSourceClient(context, 'furaffinity.net');
      if (!mounted) return;
      if (exact != null && hasFurAffinitySession(exact.identity.headers)) {
        exact.posts.partialPostCache.savePage([
          furAffinityFeedPartialPost(item, furAffinityId),
        ]);
        pushPostLoadingPage(context, furAffinityId, clientOverride: exact);
        return;
      }
      // No signed-in FurAffinity identity: fall through to the
      // generic resolution, whose failure is shown honestly
      // below instead of opening the embedded browser.
    }
    if (parseCharacterPublicationLink(openLink) != null) {
      // The stored FurAffinity session rides the resolution
      // when the tree provides the identities (a bare test
      // context has none — public posts resolve without it).
      String? furAffinityCookie;
      String? tailspaceCookie;
      try {
        furAffinityCookie = mounted
            ? await furAffinitySessionCookie(context)
            : null;
      } on Object catch (_) {
        furAffinityCookie = null;
      }
      try {
        if (mounted) {
          tailspaceCookie = await tailspaceSessionCookie(context);
        }
      } on Object catch (_) {
        tailspaceCookie = null;
      }
      final PublicationLinkResolution resolution =
          await (widget.resolveLink ?? resolvePublicationLink)(
            openLink,
            furAffinityCookie: furAffinityCookie,
            tailspaceCookie: tailspaceCookie,
          );
      if (resolution is PublicationLinkResolved && mounted) {
        final Client? override = await _clientOverrideForHost(resolution.host);
        if (!mounted) return;
        if (openPool) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) {
                final Widget page = TailspacePoolReaderPage(
                  pool: tailspacePoolFromPost(resolution.post),
                  cover: resolution.post.preview,
                  url: openLink,
                );
                return override == null
                    ? preserveClientRoute(context, page)
                    : Provider<Client>.value(value: override, child: page);
              },
            ),
          );
        } else {
          pushResolvedPostDetail(
            context,
            resolution.post,
            clientOverride: override,
          );
        }
        return;
      }
      if (parseBoothLink(openLink)?.kind == 'item') {
        if (!mounted) return;
        final String message = resolution is PublicationLinkFailed
            ? resolution.message
            : 'That BOOTH item could not be loaded.';
        ScaffoldMessenger.of(context).showSnackBar(
          postFailureSnackBar(context, url: openLink, message: message),
        );
        return;
      }
      if (parseTailspaceLink(openLink) != null) {
        // Tailspace post/comic: Gallery viewer or an honest
        // error — never the embedded browser reader.
        if (!mounted) return;
        final String message = resolution is PublicationLinkFailed
            ? resolution.message
            : 'That Tailspace post could not be loaded.';
        ScaffoldMessenger.of(context).showSnackBar(
          postFailureSnackBar(context, url: openLink, message: message),
        );
        return;
      }
      if (parseDeviantArtLink(openLink)?.kind == 'deviation') {
        // DeviantArt deviation: Gallery viewer or an honest
        // error — never the embedded browser reader
        // (phone 2026-12-11, Watch feed card).
        if (!mounted) return;
        final String message = resolution is PublicationLinkFailed
            ? resolution.message
            : 'That DeviantArt post could not be loaded.';
        ScaffoldMessenger.of(context).showSnackBar(
          postFailureSnackBar(context, url: openLink, message: message),
        );
        return;
      }
      if (furAffinityId != null) {
        // FurAffinity post: Gallery viewer or an honest error —
        // never the embedded browser reader.
        if (!mounted) return;
        final String message = resolution is PublicationLinkFailed
            ? resolution.message
            : 'That FurAffinity post could not be loaded.';
        ScaffoldMessenger.of(context).showSnackBar(
          postFailureSnackBar(context, url: openLink, message: message),
        );
        return;
      }
    }
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => FeedReaderPage(
          item: widget.item,
          contentBuilder: widget.readerContentBuilder,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final FeedItem item = widget.item;
    final List<String> manualTags = mark?.customTags ?? const [];
    final String rawNote = mark?.notes ?? '';
    final String? note = rawNote.trim().isEmpty ? null : rawNote.trim();
    // §596: the whole card is cover + translucent grey box:
    // title, source, date/kind, summary, tags and note all
    // ride inside the box over the cover (or its fallback),
    // actions white in the box — no solid block below.
    final bool hasDetails =
        item.summary != null ||
        item.nsfw ||
        item.tags.isNotEmpty ||
        manualTags.isNotEmpty ||
        note != null ||
        fanboxCreatorIdFromItem(item) != null;
    Widget tagChip(String label, {bool manual = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white24,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (manual) ...[
            const Icon(Icons.edit, size: 12, color: Colors.white70),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ],
      ),
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _openReader,
        child: Stack(
          children: [
            MediaKindOverlay(
              showBadge: false,
              kind: switch (mediaKindForNames([item.mediaUrl, item.imageUrl])) {
                MediaKind.file => switch (item.kind) {
                  FeedItemKind.video => MediaKind.video,
                  FeedItemKind.audio => MediaKind.audio,
                  FeedItemKind.article => MediaKind.image,
                },
                final MediaKind kind => kind,
              },
              child: item.imageUrl == null
                  ? _headerFallback(item, height: hasDetails ? 260 : 180)
                  : CachedNetworkImage(
                      imageUrl: item.imageUrl!,
                      httpHeaders: mediaHttpHeaders(item.imageUrl!),
                      height: hasDetails ? 260 : 180,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      cacheManager: context.read<BaseCacheManager>(),
                      placeholder: (context, url) =>
                          _headerFallback(item, height: hasDetails ? 260 : 180),
                      errorWidget: (context, url, error) =>
                          _headerFallback(item, height: hasDetails ? 260 : 180),
                    ),
            ),
            // §581 Feeds: source bubble + category bubble.
            Positioned(
              top: 4,
              left: 4,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: const BoxDecoration(
                        color: Colors.black45,
                        shape: BoxShape.circle,
                      ),
                      child: FeedSourceIcon(feedUrl: item.feedUrl, size: 18),
                    ),
                  ),
                  const SizedBox(width: 6),
                  CornerBubbleIcon(icon: feedItemKindIcon(item.kind)),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: TranslucentCoverStrip(
                title: item.title,
                subtitle: item.feedTitle,
                trailing: IconTheme(
                  data: const IconThemeData(color: Colors.white),
                  child: FeedItemActions(
                    direction: Axis.horizontal,
                    key: ValueKey(item.link),
                    item: item,
                  ),
                ),
                details: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (fanboxCreatorIdFromItem(item) != null)
                      FanboxCreatorRow(item: item),
                    IgnorePointer(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            [
                              if (item.published != null)
                                DateFormatting.dateTime(
                                  item.published!.toLocal(),
                                ),
                              item.kind.label,
                            ].join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          if (item.summary != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              item.summary!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                          if (item.nsfw ||
                              item.tags.isNotEmpty ||
                              manualTags.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                if (item.nsfw) tagChip('NSFW'),
                                for (final String tag in item.tags)
                                  tagChip(tag),
                                for (final String tag in manualTags)
                                  tagChip(tag, manual: true),
                              ],
                            ),
                          ],
                          if (note != null) ...[
                            const SizedBox(height: 6),
                            Text(note, style: const TextStyle(fontSize: 12)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // §670: opening feedback on the card itself, above
            // cover and strip, while the source resolves.
            if (_opening)
              const Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black38,
                    child: Center(
                      child: HexagonalLoadingIndicator(
                        key: Key('feed-card-opening'),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _headerFallback(FeedItem item, {double height = 180}) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: SizedBox(
      height: height,
      child: Center(child: Icon(feedItemKindIcon(item.kind), size: 40)),
    ),
  );
}

/// The like heart and the "+" quick-save for one feed item,
/// shared by the feed card and the reader (the same buttons in
/// both places):
///
/// - The heart marks the item as favorite (tap again unmarks).
/// - The "+" sits above the heart (mirroring the gallery post
///   detail quick-save) and opens the menu: Watch Later,
///   Mark as read, Edit (custom tags + notes), Download, Open
///   in browser.
///
/// [contentSnapshot] is the offline content Download stores
/// (the feed item's HTML body by default — [FeedItem.content];
/// the wiki reader passes the article's blocks JSON instead, so
/// a downloaded wiki article renders offline from its blocks).
/// A download with no content still sets the saved flag, so the
/// item shows in Saved — the reader then falls back to the live
/// fetch.
///
/// The buttons hide when the tree provides no [AppStorage]
/// (see [_maybeStudioRepository]) — the card and the reader
/// still render without them.
class FeedItemActions extends StatefulWidget {
  const FeedItemActions({
    super.key,
    required this.item,
    this.direction = Axis.vertical,
    this.contentSnapshot,
    this.contentSnapshotLoader,
    this.markKeyOverride,
    this.downloadCategory = DownloadCategory.feeds,
    this.extraMenuItems = const [],
    this.onExtraAction,
    this.shareBody,
    this.shareImageUrls,
    this.shareTags,
    this.shareUrl = unsetShareUrl,
    this.shareContentLoader,
  });

  /// §495: sentinel for [shareUrl] — "no override, share
  /// [FeedItem.link]" as opposed to an explicit null ("this
  /// content has no original link", e.g. a local lore entry).
  static const Object unsetShareUrl = Object();

  /// §495: complete Share/Export overrides for surfaces
  /// whose [FeedItem] is only a card stub (Lore/Wiki entries
  /// and wiki articles: the item carries an excerpt and one
  /// cover, the document must carry every block, image and
  /// tag). Null keeps the item's own summary/image/tags.
  final String? shareBody;
  final List<String>? shareImageUrls;
  final List<String>? shareTags;

  /// §495: the original link to share, when it differs from
  /// [FeedItem.link] (which stays the mark/download key).
  /// [unsetShareUrl] shares the link; null shares no link.
  final Object? shareUrl;

  /// §495: async variant for complete content that must be
  /// resolved first (a wiki article behind a search card,
  /// linked character names on a lore entry). A null or
  /// failed load falls back to the overrides/item stub.
  final Future<
    ({String? body, List<String> imageUrls, List<String> tags, String? url})?
  >
  Function()?
  shareContentLoader;

  /// §389: extra options merged into the "+" menu (Lore/Wiki
  /// folder actions live here, no separate ⋮ button).
  final List<PopupMenuEntry<String>> extraMenuItems;
  final Future<void> Function(String action)? onExtraAction;

  final FeedItem item;

  /// Mark key override (Lore entries use `lore:<id>` so they
  /// never leak into Feeds saved sections).
  final String? markKeyOverride;

  /// Downloads category this surface fills (task 10): feeds
  /// by default, wikis from the wiki reader/card.
  final DownloadCategory downloadCategory;

  /// Vertical on the card (the "+" above the heart), horizontal
  /// in the reader's app bar.
  final Axis direction;

  /// The content Download stores for offline reading, when any.
  final String? Function()? contentSnapshot;

  /// Async variant for content that must be fetched first
  /// (a wiki article from a search card, a full Flayrah body).
  final Future<String?> Function()? contentSnapshotLoader;

  @override
  State<FeedItemActions> createState() => _FeedItemActionsState();
}

class _FeedItemActionsState extends State<FeedItemActions>
    with _FeedMarkWatcher {
  @override
  String get markKey => widget.markKeyOverride ?? widget.item.link;

  /// Snapshots the item into the mark, so Favorites / Watch
  /// Later / History can render the item after the feed
  /// refreshes (the live feed may no longer carry it).
  Future<void> _setFields({
    bool? favorite,
    bool? watchLater,
    bool? read,
    bool? saved,
    bool? nsfw,
    String? content,
  }) async {
    final FeedItem item = widget.item;
    await studio?.setFeedMarkFields(
      markKey,
      favorite: favorite,
      watchLater: watchLater,
      read: read,
      saved: saved,
      nsfw: nsfw,
      content: content,
      title: item.title,
      feedTitle: item.feedTitle,
      imageUrl: item.imageUrl,
    );
  }

  /// The offline content Download stores for this item: the
  /// `contentSnapshot` override when given (the wiki reader's
  /// blocks JSON), else the feed item's own HTML body.
  String? get _downloadContent =>
      widget.contentSnapshot?.call() ?? widget.item.content;

  /// §301: Download stores the complete article with its
  /// images inlined, never the list-card stub. A FANBOX list
  /// item carries no body at all (post.info has it), an
  /// excerpt carries only its intro, and remote `<img>` URLs
  /// are dead offline — so resolve the full item first, then
  /// inline its images into the stored snapshot.
  Future<({FeedItem item, OfflineFeedSnapshot? snapshot})>
  _loadDownloadSnapshot() async {
    FeedItem item = widget.item;
    String? content = _downloadContent;
    final Future<String?> Function()? loader = widget.contentSnapshotLoader;
    if (loader != null) {
      try {
        final String? loaded = await loader();
        if (loaded != null && loaded.isNotEmpty) content = loaded;
      } on Object catch (_) {
        // Fall back to whatever snapshot the item already has.
      }
    }
    // Wiki blocks JSON is not HTML: it stores as-is (its own
    // reader renders it), never image-inlined here.
    final bool blocksJson =
        content != null && content.trimLeft().startsWith('[');
    if (!blocksJson) {
      try {
        final String? fanboxPostId = fanboxPostIdFromLink(item.link);
        if (fanboxPostId != null &&
            offlineSnapshotIsIncomplete(content, title: item.title)) {
          item = await fetchFanboxPost(
            fanboxPostId,
            headers: mounted ? await fanboxSessionHeaders(context) : null,
          );
          content = item.content;
        } else if (item.isExcerpt ||
            parseFListThreadId(item.link) != null ||
            offlineSnapshotIsIncomplete(content, title: item.title)) {
          if (mounted) {
            final FeedItem full = await resolveFeedItemForReader(context, item);
            if (full.content != null && full.content!.isNotEmpty) {
              item = full;
              content = full.content;
            }
          }
        }
      } on Object catch (_) {
        // Keep whatever body we have rather than failing the
        // download outright; the snapshot builder still
        // inlines its images.
      }
    }
    if (content == null || content.trim().isEmpty) {
      return (item: item, snapshot: null);
    }
    if (blocksJson) {
      return (
        item: item,
        snapshot: OfflineFeedSnapshot(
          html: content,
          inlinedImages: 0,
          failedImages: 0,
        ),
      );
    }
    final OfflineFeedSnapshot snapshot = await buildOfflineFeedSnapshot(
      content,
      baseUrl: item.link,
      coverUrl: item.imageUrl,
    );
    return (item: item, snapshot: snapshot);
  }

  @override
  Widget build(BuildContext context) {
    if (studio == null) return const SizedBox.shrink();
    final bool favorite = mark?.favorite ?? false;
    final bool watchLater = mark?.watchLater ?? false;
    final bool read = mark?.read ?? false;
    final bool saved = mark?.saved ?? false;
    final bool savedIncomplete =
        saved &&
        offlineSnapshotIsIncomplete(mark?.content, title: widget.item.title);
    return Flex(
      direction: widget.direction,
      mainAxisSize: MainAxisSize.min,
      children: [
        PopupMenuButton<String>(
          icon: const Icon(Icons.add),
          padding: EdgeInsets.zero,
          tooltip: context.tr('Save options'),
          onSelected: (String action) async {
            switch (action) {
              case 'watch_later':
                await _setFields(watchLater: !watchLater);
              case 'read':
                await _setFields(read: !read);
              case 'edit':
                if (context.mounted) {
                  await showFeedItemEditDialog(
                    context,
                    item: widget.item,
                    mark: mark,
                  );
                }
              case 'download':
                // §301: a download stored before the full-
                // snapshot fix can be a title-only stub; tapping
                // Download on it repairs it instead of removing.
                final bool repair =
                    saved &&
                    offlineSnapshotIsIncomplete(
                      mark?.content,
                      title: widget.item.title,
                    );
                if (saved && !repair) {
                  await _setFields(saved: false, content: null);
                  await studio?.removeDownloadFor(
                    widget.downloadCategory,
                    widget.item.link,
                  );
                } else {
                  final ({FeedItem item, OfflineFeedSnapshot? snapshot})
                  loaded = await _loadDownloadSnapshot();
                  final String? content = loaded.snapshot?.html;
                  await _setFields(saved: true, content: content);
                  // Task 10: the same download fills Downloads
                  // with the full info; the offline copy itself
                  // stays in the mark, in the app.
                  final int? downloadId = await studio?.recordDownload(
                    StudioDownload(
                      category: widget.downloadCategory,
                      title: widget.item.title,
                      source: widget.item.feedTitle,
                      url: widget.item.link,
                      metadata: {
                        'mark_key': markKey,
                        'dedupe_key': 'mark:$markKey',
                        'feed_url': widget.item.feedUrl,
                        if (widget.item.imageUrl != null)
                          'image_url': widget.item.imageUrl,
                        if (widget.item.summary != null)
                          'summary': widget.item.summary,
                        if (widget.item.mediaUrl != null)
                          'media_url': widget.item.mediaUrl,
                        if (widget.item.published != null)
                          'published': widget.item.published!.toIso8601String(),
                        'kind': widget.item.kind.name,
                        'tags': widget.item.tags,
                        'has_offline_content':
                            content != null && content.isNotEmpty,
                        'offline_images_inlined':
                            loaded.snapshot?.inlinedImages ?? 0,
                        'offline_images_failed':
                            loaded.snapshot?.failedImages ?? 0,
                      },
                      nsfw: widget.item.nsfw || (mark?.nsfw ?? false),
                    ),
                  );
                  if (context.mounted) {
                    final int failedImages = loaded.snapshot?.failedImages ?? 0;
                    showDownloadRecordedSnackBar(
                      context,
                      message: failedImages > 0
                          ? 'Downloaded ${widget.item.title} '
                                '($failedImages image(s) could not be '
                                'saved offline)'
                          : 'Downloaded ${widget.item.title}',
                      category: widget.downloadCategory,
                      downloadId: downloadId,
                    );
                  }
                }
              case 'nsfw':
                final bool next = !(mark?.nsfw ?? false);
                await _setFields(nsfw: next);
                await ContentMarks.instance.setElementNsfw(
                  markKey.startsWith('lore:')
                      ? markKey
                      : 'feed:${widget.item.link}',
                  next,
                );
              case 'share':
              case 'export':
                // §495: complete-content overrides (Lore/
                // Wiki) win over the card stub; the loader
                // resolves first when given, and a failed
                // load falls back instead of failing Share.
                // Without overrides the item itself exports
                // complete: full body (the stored snapshot
                // or the reader's resolved body when either
                // is fuller than the card's), every image,
                // the feed tags plus the user's own mark
                // tags, and the mark notes.
                FeedItem exportItem = widget.item;
                // §539: a FANBOX card carries only excerpt +
                // cover; exporting it as-is was incomplete
                // (no post images, avatar as extra). Bring
                // the full post.info body/images first; a
                // restricted post keeps its public excerpt
                // and supporters-only note, never invented.
                final String? fanboxPostId = fanboxPostIdFromLink(
                  widget.item.link,
                );
                bool fanboxResolved = false;
                if (fanboxPostId != null &&
                    widget.shareBody == null &&
                    widget.shareContentLoader == null) {
                  try {
                    final FeedItem full = await fetchFanboxPost(
                      fanboxPostId,
                      headers: await fanboxSessionHeaders(context),
                    );
                    if (full.hasContent &&
                        full.content!.length >
                            (exportItem.content?.length ?? 0)) {
                      exportItem = full.copyWith(
                        feedTitle: widget.item.feedTitle,
                        feedUrl: widget.item.feedUrl,
                        tags: full.tags.isNotEmpty
                            ? full.tags
                            : widget.item.tags,
                      );
                      fanboxResolved = true;
                    }
                  } on Object catch (_) {
                    // Fall back to the card item.
                  }
                  if (!context.mounted) return;
                }
                bool htmlBody(String? value) =>
                    value != null &&
                    value.trim().isNotEmpty &&
                    !value.trimLeft().startsWith('[') &&
                    !value.trimLeft().startsWith('{');
                final String? storedContent = mark?.content;
                // §561: only some FANBOX exports showed
                // base64 — the downloaded ones. Their stored
                // offline snapshot inlines images as data
                // URIs and is always "longer", so it replaced
                // the resolved remote FANBOX body. Keep the
                // remote full body when it resolved; the
                // snapshot remains the fallback otherwise.
                if (!fanboxResolved &&
                    htmlBody(storedContent) &&
                    storedContent!.length > (exportItem.content?.length ?? 0)) {
                  exportItem = exportItem.copyWith(
                    content: storedContent,
                    isExcerpt: feedContentIsExcerpt(
                      storedContent,
                      exportItem.link,
                    ),
                  );
                }
                if (widget.shareBody == null &&
                    widget.shareContentLoader == null &&
                    widget.contentSnapshotLoader != null &&
                    (exportItem.isExcerpt || !exportItem.hasContent)) {
                  try {
                    final String? loaded =
                        await widget.contentSnapshotLoader!();
                    if (htmlBody(loaded) &&
                        loaded!.length > (exportItem.content?.length ?? 0)) {
                      exportItem = exportItem.copyWith(
                        content: loaded,
                        isExcerpt: false,
                      );
                    }
                  } on Object catch (_) {
                    // Fall back to the body the item carries.
                  }
                }
                // §564/§565: Gallery-source feed stub
                // (SoFurry/FA/tag): resolve the full post
                // document first, so export carries image
                // AND description/artist/tags/sources like
                // Gallery — never image without the rest.
                PostDocument? galleryDocument;
                if (widget.shareBody == null &&
                    widget.shareContentLoader == null &&
                    fanboxPostId == null) {
                  galleryDocument = await resolveGalleryFeedExportDocument(
                    context,
                    exportItem,
                  );
                  if (!context.mounted) return;
                }
                // §560: generic excerpt feeds (Global Furry
                // Television) export the full article, not
                // the card excerpt — same resolution as
                // reader open/Download, FANBOX above included.
                if (widget.shareBody == null &&
                    widget.shareContentLoader == null &&
                    fanboxPostId == null) {
                  if (galleryDocument == null) {
                    exportItem = await resolveFeedItemForExport(
                      exportItem,
                      resolver: (item) =>
                          resolveFeedItemForReader(context, item),
                      forceResolve: parseFListThreadId(exportItem.link) != null,
                    );
                  }
                  if (!context.mounted) return;
                }
                String? shareBody =
                    widget.shareBody ??
                    galleryDocument?.body ??
                    exportItem.exportBody;
                List<String> shareImages =
                    widget.shareImageUrls ??
                    (galleryDocument != null &&
                            galleryDocument.imageUrls.isNotEmpty
                        ? galleryDocument.imageUrls
                        : exportItem.exportImages);
                List<String> shareTags = {
                  ...(widget.shareTags ??
                      (galleryDocument != null &&
                              galleryDocument.tags.isNotEmpty
                          ? galleryDocument.tags
                          : widget.item.tags)),
                  ...?mark?.customTags,
                }.toList();
                String? shareUrl =
                    identical(widget.shareUrl, FeedItemActions.unsetShareUrl)
                    ? widget.item.link
                    : widget.shareUrl as String?;
                final Future<
                  ({
                    String? body,
                    List<String> imageUrls,
                    List<String> tags,
                    String? url,
                  })?
                >
                Function()?
                shareLoader = widget.shareContentLoader;
                if (shareLoader != null) {
                  try {
                    final loaded = await shareLoader();
                    if (loaded != null) {
                      shareBody = loaded.body ?? shareBody;
                      if (loaded.imageUrls.isNotEmpty) {
                        shareImages = loaded.imageUrls;
                      }
                      if (loaded.tags.isNotEmpty) shareTags = loaded.tags;
                      shareUrl = loaded.url;
                    }
                  } on Object catch (_) {
                    // Fall back to the overrides/item stub.
                  }
                }
                // §495: mark notes join after the loader, so
                // a resolved complete body never drops them.
                final String markNotes = mark?.notes.trim() ?? '';
                if (markNotes.isNotEmpty) {
                  shareBody = [
                    if ((shareBody ?? '').trim().isNotEmpty) shareBody!.trim(),
                    '## Notes\n$markNotes',
                  ].join('\n\n');
                }
                if (!context.mounted) return;
                await Share.chooseDocument(
                  context,
                  export: action == 'export',
                  title: galleryDocument?.title ?? exportItem.title,
                  subtitle: galleryDocument?.subtitle ?? exportItem.feedTitle,
                  url: shareUrl,
                  body: (shareBody ?? '').trim().isEmpty ? null : shareBody,
                  tags: shareTags,
                  imageUrls: shareImages,
                );
              case 'wallpaper':
                // §399: feed image as background.
                if (widget.item.imageUrl != null) {
                  await showWallpaperResult(
                    context,
                    setBackgroundFromUrl(
                      widget.item.imageUrl!,
                      title: widget.item.title,
                    ),
                  );
                }
              case 'browser':
                await launch(widget.item.link);
              default:
                await widget.onExtraAction?.call(action);
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem<String>(
              value: 'watch_later',
              child: Row(
                children: [
                  Icon(watchLater ? Icons.check : Icons.watch_later_outlined),
                  const SizedBox(width: 16),
                  Flexible(
                    child: Text(
                      watchLater ? 'Remove from Watch Later' : 'Watch Later',
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuItem<String>(
              value: 'read',
              child: Row(
                children: [
                  Icon(
                    read
                        ? Icons.remove_circle_outline
                        : Icons.mark_email_read_outlined,
                  ),
                  const SizedBox(width: 16),
                  Flexible(
                    child: Text(read ? 'Mark as unread' : 'Mark as read'),
                  ),
                ],
              ),
            ),
            PopupMenuItem<String>(
              value: 'edit',
              child: Row(
                children: [
                  Icon(Icons.edit_outlined),
                  SizedBox(width: 16),
                  Flexible(child: Text(context.tr('Edit tags and notes'))),
                ],
              ),
            ),
            PopupMenuItem<String>(
              value: 'download',
              child: Row(
                children: [
                  Icon(
                    saved && !savedIncomplete
                        ? Icons.check
                        : Icons.download_outlined,
                  ),
                  const SizedBox(width: 16),
                  Flexible(
                    child: Text(
                      savedIncomplete
                          ? 'Complete download'
                          : saved
                          ? 'Remove download'
                          : 'Download',
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuItem<String>(
              value: 'nsfw',
              child: Row(
                children: [
                  Icon(
                    (mark?.nsfw ?? false)
                        ? Icons.check
                        : Icons.visibility_off_outlined,
                  ),
                  const SizedBox(width: 16),
                  Flexible(
                    child: Text(
                      (mark?.nsfw ?? false) ? 'Unmark NSFW' : 'Mark NSFW',
                    ),
                  ),
                ],
              ),
            ),
            Share.popupMenuItem(context: context),
            Share.exportPopupMenuItem(context: context),
            if (wallpaperImageUrl(widget.item.imageUrl))
              wallpaperPopupMenuItem(),
            ...widget.extraMenuItems,
            if (!markKey.startsWith('lore:'))
              PopupMenuItem<String>(
                value: 'browser',
                child: Row(
                  children: [
                    Icon(Icons.open_in_browser),
                    SizedBox(width: 16),
                    Flexible(child: Text(context.tr('Open in browser'))),
                  ],
                ),
              ),
          ],
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 36, height: 36),
          icon: Icon(
            favorite ? Icons.favorite : Icons.favorite_border,
            color: favorite ? Colors.pinkAccent : null,
          ),
          tooltip: favorite && fanboxPostIdFromLink(widget.item.link) != null
              ? fanboxLikeOneWayMessage
              : favorite
              ? 'Remove from favorites'
              : 'Add to favorites',
          onPressed: () async {
            final String? fanboxPostId = fanboxPostIdFromLink(widget.item.link);
            if (fanboxPostId != null && favorite) {
              // §342 FANBOX like is one-way: never attempt
              // an unlike, say so honestly instead.
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text(fanboxLikeOneWayMessage)),
              );
              return;
            }
            if (fanboxPostId != null && !favorite) {
              // Existing heart = FANBOX like too (post.likePost).
              try {
                await likeFanboxPost(
                  fanboxPostId,
                  headers: await fanboxSessionHeaders(context),
                );
              } on Object catch (error) {
                showFanboxWriteError(context, error);
                return;
              }
            }
            await _setFields(favorite: !favorite);
          },
        ),
      ],
    );
  }
}

/// The Edit dialog for one feed item (the "+" menu's Edit):
/// custom tags (comma-separated — the Feeds search matches
/// them) and a note (shown at the bottom of the card, and
/// matched by the Feeds search too). Saving stores the item's
/// title/feed/image snapshots alongside, so the saved sections
/// can render the item after the feed refreshes.
///
/// The dialog owns its controllers (a dialog must dispose them
/// when its own subtree is disposed, not right after
/// `showDialog` returns — the route still animates out then,
/// its TextFields still mounted, and using a disposed
/// controller throws).
Future<void> showFeedItemEditDialog(
  BuildContext context, {
  required FeedItem item,
  FeedMark? mark,
}) async {
  final StudioRepository? repository = _maybeStudioRepository(context);
  if (repository == null) return;
  final ({String tags, String notes})? saved =
      await showDialog<({String tags, String notes})>(
        context: context,
        builder: (context) => _FeedItemEditDialog(mark: mark),
      );
  if (saved == null) return;
  final List<String> tags = [];
  for (final String tag in saved.tags.split(',')) {
    final String trimmed = tag.trim();
    if (trimmed.isNotEmpty && !tags.contains(trimmed)) tags.add(trimmed);
  }
  await repository.setFeedMarkFields(
    item.link,
    customTags: tags,
    notes: saved.notes.trim(),
    title: item.title,
    feedTitle: item.feedTitle,
    imageUrl: item.imageUrl,
  );
}

class _FeedItemEditDialog extends StatefulWidget {
  const _FeedItemEditDialog({this.mark});

  final FeedMark? mark;

  @override
  State<_FeedItemEditDialog> createState() => _FeedItemEditDialogState();
}

class _FeedItemEditDialogState extends State<_FeedItemEditDialog> {
  late final TextEditingController _tagsController = TextEditingController(
    text: (widget.mark?.customTags ?? []).join(', '),
  );
  late final TextEditingController _notesController = TextEditingController(
    text: widget.mark?.notes ?? '',
  );

  @override
  void dispose() {
    _tagsController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Edit tags and notes')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _tagsController,
            decoration: InputDecoration(
              labelText: 'Tags',
              hintText: context.tr('tag one, tag two'),
              border: OutlineInputBorder(),
            ),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notesController,
            decoration: InputDecoration(
              labelText: 'Note',
              hintText: context.tr('A note for this item'),
              border: OutlineInputBorder(),
            ),
            maxLines: 4,
            minLines: 2,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(
            context,
          ).pop((tags: _tagsController.text, notes: _notesController.text)),
          child: Text(context.tr('Save')),
        ),
      ],
    );
  }
}

/// The manage view: the subscribed feeds with add / remove.
/// Adding fetches the feed once to prove the URL works and to
/// take the feed's own title; a bad URL or a feed that cannot be
/// read is rejected with its error instead of being saved.
class FeedsManagePage extends StatefulWidget {
  const FeedsManagePage({
    super.key,
    this.client,
    this.furAffinitySignedIn,
    this.onFurAffinitySignIn,
    this.initialUrl = '',
    this.initialSource,
    this.autoAdd = false,
  });
  final bool autoAdd;

  /// A shared link to prefill in the add-feed dialog.
  final String initialUrl;

  final String? initialSource;

  /// Test seam, like [FeedsPage.client].
  final FeedClient? client;

  /// Test seam: whether the FurAffinity card counts as signed in
  /// (see [_AddFeedDialog.furAffinitySignedIn]). Production
  /// passes nothing and the dialog checks the stored identities.
  final bool? furAffinitySignedIn;

  /// Test seam: the sign-in flow the FurAffinity card opens when
  /// signed out (see [_AddFeedDialog.onFurAffinitySignIn]).
  /// Production passes nothing and the dialog opens the account
  /// switcher / Resolve page.
  final Future<void> Function(BuildContext context)? onFurAffinitySignIn;

  @override
  State<FeedsManagePage> createState() => _FeedsManagePageState();
}

class _FeedsManagePageState extends State<FeedsManagePage> {
  late final FeedRepository _repository = FeedRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final FeedClient _client = widget.client ?? FeedClient();

  late Future<List<FeedSubscription>> _feedsFuture = _repository.all();

  @override
  void initState() {
    super.initState();
    FeedRepository.version.addListener(_refresh);
    if (widget.initialUrl.isNotEmpty || widget.autoAdd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showAddDialog();
      });
    }
  }

  @override
  void dispose() {
    FeedRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    // Block body: the arrow form `() => _feedsFuture =
    // _repository.all()` returns the Future, and setState
    // asserts its callback does not return one (thrown when a
    // feed insert from the add dialog notifies the repository
    // version listener while this page sits behind it).
    setState(() {
      _feedsFuture = _repository.all();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          leading: const PageCloseButton(),
          title: Text(context.tr('Manage feeds')),
          actions: [
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: context.tr('Add a feed'),
              onPressed: _showAddDialog,
            ),
          ],
        ),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: FeedRepository.version,
          builder: (context, _, _) => FutureBuilder<List<FeedSubscription>>(
            future: _feedsFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text(context.tr('Failed to load the feeds')),
                );
              }
              final List<FeedSubscription> feeds = snapshot.data ?? const [];
              if (feeds.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.rss_feed, size: 48),
                        const SizedBox(height: 16),
                        Text(
                          context.tr('No feeds yet'),
                          style: TextStyle(fontSize: 20),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.tr(
                            'Add an RSS, Atom or JSON feed URL — a furry news site, a YouTube channel feed, a podcast feed. A YouTube channel page URL works too: paste the channel link and the app builds the feed URL from it. An RSS-Bridge URL (a bridge feed from rss-bridge.org) works like any other feed URL.',
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _showAddDialog,
                          icon: const Icon(Icons.add),
                          label: Text(context.tr('Add a feed')),
                        ),
                      ],
                    ),
                  ),
                );
              }
              return ListView(
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                children: [
                  for (final FeedSubscription feed in feeds)
                    Card(
                      child: ListTile(
                        leading: fanboxFeedCreatorId(feed.url) != null
                            ? FanboxSubscriptionIcon(
                                creatorId: fanboxFeedCreatorId(feed.url)!,
                                size: 40,
                              )
                            : Icon(
                                isTelegramFeedUrl(feed.url)
                                    ? Icons.telegram
                                    : Icons.rss_feed,
                              ),
                        title: Text(feed.displayTitle),
                        subtitle: Text(
                          '${feed.category.label}'
                          '${feed.nsfw ? ' • NSFW' : ''}'
                          '${isFurAffinityFeedUrl(feed.url) ? ' • ${furAffinityFeedContentFromUrl(feed.url).label}' : ''}'
                          ' • ${feed.url}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => _editFeed(feed),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: Icon(
                                feed.nsfw
                                    ? Icons.visibility_off
                                    : Icons.visibility_off_outlined,
                              ),
                              tooltip: feed.nsfw ? 'Unmark NSFW' : 'Mark NSFW',
                              onPressed: () async {
                                await _repository.update(
                                  feed.copyWith(nsfw: !feed.nsfw),
                                );
                                await ContentMarks.instance.setElementNsfw(
                                  'feed-source:${feed.url}',
                                  !feed.nsfw,
                                );
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.edit_outlined),
                              tooltip: context.tr('Edit feed'),
                              onPressed: () => _editFeed(feed),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete),
                              tooltip: context.tr('Remove feed'),
                              onPressed: () async {
                                await _repository.delete(feed.id!);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Removed ${feed.displayTitle}',
                                      ),
                                    ),
                                  );
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _editFeed(FeedSubscription feed) async {
    bool nsfw = feed.nsfw;
    FeedCategory category = feed.category;
    FurAffinityFeedContent faContent = furAffinityFeedContentFromUrl(feed.url);
    final bool? saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Edit ${feed.displayTitle}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('NSFW'),
                subtitle: Text(context.tr('Hide this feed while NSFW is off.')),
                value: nsfw,
                onChanged: (value) =>
                    setDialogState(() => nsfw = value ?? false),
              ),
              if (isFurAffinityFeedUrl(feed.url)) ...[
                _FurAffinityContentSelector(
                  value: faContent,
                  onChanged: (value) => setDialogState(() => faContent = value),
                ),
                const SizedBox(height: 12),
              ],
              FeedCategoryDropdown(
                value: category,
                onChanged: (value) => setDialogState(() => category = value),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(context.tr('Save')),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      await _repository.update(
        feed.copyWith(
          url: isFurAffinityFeedUrl(feed.url)
              ? furAffinityFeedUrlFor(faContent)
              : feed.url,
          nsfw: nsfw,
          category: category,
        ),
      );
      await ContentMarks.instance.setElementNsfw(
        'feed-source:${feed.url}',
        nsfw,
      );
    }
  }

  Future<void> _showAddDialog({String? initialSource}) async {
    final bool? added = await showDialog<bool>(
      context: context,
      builder: (context) => _AddFeedDialog(
        repository: _repository,
        client: _client,
        initialUrl: widget.initialUrl,
        initialSource: initialSource ?? widget.initialSource,
        furAffinitySignedIn: widget.furAffinitySignedIn,
        onFurAffinitySignIn: widget.onFurAffinitySignIn,
      ),
    );
    if (added == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('Feed added'))));
    }
  }
}

/// The Add-a-feed dialog, owning its own controller (see
/// [showFeedItemEditDialog]: disposing right after `showDialog`
/// returns uses a disposed controller while the route still
/// animates out — and this TextField has autofocus, which
/// makes the focus issue likelier).
/// §432 Submissions / Journals / Both selector, shared by the
/// add-feed FurAffinity options and the edit-feed dialog.
class _FurAffinityContentSelector extends StatelessWidget {
  const _FurAffinityContentSelector({
    required this.value,
    required this.onChanged,
  });

  final FurAffinityFeedContent value;
  final ValueChanged<FurAffinityFeedContent>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.tr('Content')),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final FurAffinityFeedContent content
                in FurAffinityFeedContent.values)
              ChoiceChip(
                label: Text(content.label),
                selected: value == content,
                onSelected: onChanged == null
                    ? null
                    : (_) => onChanged!(content),
              ),
          ],
        ),
      ],
    );
  }
}

class _AddFeedDialog extends StatefulWidget {
  const _AddFeedDialog({
    required this.repository,
    required this.client,
    this.initialUrl = '',
    this.initialSource,
    this.furAffinitySignedIn,
    this.onFurAffinitySignIn,
  });

  final FeedRepository repository;

  final FeedClient client;

  final String initialUrl;

  final String? initialSource;

  /// Test seam: whether the FurAffinity card counts as signed in.
  /// Null (production) means the dialog checks the stored
  /// identities live ([furAffinityFeedSignedIn]).
  final bool? furAffinitySignedIn;

  /// Test seam: the sign-in flow the FurAffinity card opens when
  /// signed out. Null (production) means [openFurAffinitySignIn]
  /// — the account switcher, or the Resolve page when FurAffinity
  /// is the active identity.
  final Future<void> Function(BuildContext context)? onFurAffinitySignIn;

  @override
  State<_AddFeedDialog> createState() => _AddFeedDialogState();
}

class _AddFeedDialogState extends State<_AddFeedDialog> {
  late final TextEditingController _urlController = TextEditingController(
    text: widget.initialUrl,
  );

  final TextEditingController _resolverController = TextEditingController();

  FeedCategory _category = FeedCategory.general;

  /// The resolver card the user tapped, whose input row is open
  /// directly below that card (null when none is open).
  FeedResolverRecommendation? _selectedResolver;

  /// The source whose inline form is open directly below its
  /// card: a fixed recommendation, a resolver, a virtual feed,
  /// or the custom-feed card at the end of the list.
  String? _selectedSource;

  /// Whether the FurAffinity card counts as signed in: null
  /// while the live check is still running (the card shows the
  /// sign-in note until it answers).
  bool? _faSignedIn;

  /// Whether a manually added Tailspace Custom Host identity
  /// exists. Tailspace is never a preset/recommendation: its
  /// feed group only appears for that existing account (and
  /// only while custom hosts are enabled). Null while checking.
  bool? _hasTailspaceIdentity;

  String? _error;

  bool _busy = false;

  /// The optional NSFW mark, shown for the Telegram resolver
  /// and for a pasted t.me link in the manual form.
  bool _nsfw = false;

  /// §432 FurAffinity content choice (submissions/journals/both).
  FurAffinityFeedContent _faContent = FurAffinityFeedContent.both;

  @override
  void initState() {
    super.initState();
    _selectedSource = widget.initialSource;
    if (widget.initialUrl.trim().isNotEmpty) {
      _selectedSource = 'custom';
    }
    _faSignedIn = widget.furAffinitySignedIn;
    if (_faSignedIn == null) {
      furAffinityFeedSignedIn(context).then((signedIn) {
        if (mounted) setState(() => _faSignedIn = signedIn);
      });
    }
    _checkTailspaceIdentity();
  }

  Future<void> _checkTailspaceIdentity() async {
    bool found = false;
    try {
      final List<Identity> identities = await context
          .read<IdentityClient>()
          .all();
      found = identities.any((identity) => isTailspaceHost(identity.host));
    } on Object catch (_) {
      found = false;
    }
    if (mounted) setState(() => _hasTailspaceIdentity = found);
  }

  @override
  void dispose() {
    _urlController.dispose();
    _resolverController.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    String url = _urlController.text.trim();
    if (url.isEmpty) {
      setState(() => _error = 'Enter a feed URL.');
      return;
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    // A t.me channel link becomes its guest preview feed URL.
    final String? telegramUrl = telegramFeedUrlFrom(url);
    if (telegramUrl != null) {
      await _subscribe(telegramUrl, _category, nsfw: _nsfw);
      return;
    }
    // An F-List group/forum link becomes its Groups feed.
    final String? fListPage = fListGroupUrlFromInput(url);
    if (fListPage != null && parseFListThreadId(fListPage) == null) {
      await _subscribeVirtual(
        fListGroupsFeedUrl(fListPage),
        _category,
        nsfw: true,
        title: context.tr('F-List Groups'),
      );
      return;
    }
    // DeviantArt Watch links become their virtual feeds
    // (official API, saved Gallery session): entries,
    // deviations, group deviations and Watch All.
    final String? deviantArtQuery = parseDeviantArtLink(url)?.query;
    final ({String url, String title})? watchFeed = switch (deviantArtQuery) {
      'order:rank type:reading' => (
        url: deviantArtEntriesFeedUrl,
        title: deviantArtEntriesFeedTitle,
      ),
      'order:rank deviantart:group-deviations' => (
        url: deviantArtGroupDeviationsFeedUrl,
        title: deviantArtGroupDeviationsFeedTitle,
      ),
      'order:rank deviantart:watch-all' => (
        url: deviantArtWatchAllFeedUrl,
        title: deviantArtWatchAllFeedTitle,
      ),
      'order:rank deviantart:shop' => (
        url: deviantArtShopFeedUrl,
        title: deviantArtShopFeedTitle,
      ),
      'order:rank type:reading deviantart:watch-journals' => (
        url: deviantArtJournalsFeedUrl,
        title: deviantArtJournalsFeedTitle,
      ),
      'order:rank type:reading deviantart:watch-status' => (
        url: deviantArtStatusFeedUrl,
        title: deviantArtStatusFeedTitle,
      ),
      'order:rank deviantart:watch-exclusives' => (
        url: deviantArtExclusivesFeedUrl,
        title: deviantArtExclusivesFeedTitle,
      ),
      'order:rank deviantart:watch-originals' => (
        url: deviantArtOriginalsFeedUrl,
        title: deviantArtOriginalsFeedTitle,
      ),
      'order:rank deviantart:watch-crafts' => (
        url: deviantArtCraftsFeedUrl,
        title: deviantArtCraftsFeedTitle,
      ),
      'order:rank deviantart:watch-merch' => (
        url: deviantArtMerchFeedUrl,
        title: deviantArtMerchFeedTitle,
      ),
      'order:rank deviantart:watch-premium' => (
        url: deviantArtPremiumDownloadsFeedUrl,
        title: deviantArtPremiumDownloadsFeedTitle,
      ),
      'order:rank' => (
        url: deviantArtDeviationsFeedUrl,
        title: deviantArtDeviationsFeedTitle,
      ),
      _ => null,
    };
    if (watchFeed != null) {
      await _subscribeVirtual(
        watchFeed.url,
        _category,
        nsfw: _nsfw,
        title: watchFeed.title,
      );
      return;
    }
    // Watch surfaces with no official-API equivalent
    // (Forums, Miscellaneous, Saved and Deleted folders,
    // HAR 2026-12-10) are recognized here so pasting their
    // link answers honestly instead of subscribing a dead
    // HTML feed.
    final String? watchUnsupported = switch (deviantArtQuery) {
      'order:rank deviantart:forums' => 'DeviantArt Watch Forums',
      'order:rank deviantart:misc' => 'DeviantArt Watch Miscellaneous',
      'order:rank deviantart:watch-saved' => 'DeviantArt Watch Saved',
      'order:rank deviantart:watch-deleted' => 'DeviantArt Watch Deleted',
      _ => null,
    };
    if (watchUnsupported != null) {
      setState(
        () => _error =
            '$watchUnsupported has no official-API equivalent, '
            'so FluffyHoofs cannot subscribe to it yet.',
      );
      return;
    }
    // A Tailspace personal-feed link becomes its virtual feed
    // (Custom Host website session); other Tailspace links are
    // Gallery surfaces and answer honestly here.
    if (parseBoothLink(url) != null) {
      setState(
        () => _error =
            'BOOTH is a Gallery source now: add BOOTH in '
            'Gallery sources and search user:<shop>.',
      );
      return;
    }
    final String? fanboxUrl = fanboxFeedUrlFromInput(url);
    if (fanboxUrl != null) {
      await _subscribeVirtual(
        fanboxUrl,
        _category,
        nsfw: _nsfw,
        title: fanboxUrl == fanboxHomeFeedUrl
            ? fanboxFeedTitle
            : '$fanboxFeedTitle @${fanboxFeedCreatorId(fanboxUrl)}',
      );
      return;
    }
    final String? pixivisionUrl = pixivisionFeedUrlFromInput(url);
    if (pixivisionUrl != null) {
      await _subscribe(pixivisionUrl, _category, nsfw: _nsfw);
      return;
    }
    if (pixivFeedUrlFromInput(url) case final String pixivUrl) {
      await _subscribeVirtual(
        pixivUrl,
        _category,
        nsfw: _nsfw,
        title: pixivFeedVariantForUrl(pixivUrl)?.title ?? pixivFeedTitle,
      );
      return;
    }
    if (tailspaceFeedUrlFromInput(url) != null) {
      await _subscribeVirtual(
        tailspaceFeedUrl,
        _category,
        nsfw: _nsfw,
        title: tailspaceFeedTitle,
      );
      return;
    }
    final String? tailspaceGalleryOnly = tailspaceGalleryOnlyLinkLabel(url);
    if (tailspaceGalleryOnly != null) {
      setState(
        () => _error =
            '$tailspaceGalleryOnly is a Gallery surface on your '
            'manually added Tailspace Custom Host, not a feed. '
            'Only the Tailspace personal feed can be subscribed '
            'here.',
      );
      return;
    }
    // A Pinterest board/profile link becomes its public RSS
    // feed (§206); other Pinterest links (pin, search, board
    // section) have no verified RSS and answer honestly.
    final String? pinterestUrl = pinterestFeedUrl(url);
    if (pinterestUrl != null) {
      await _subscribe(pinterestUrl, _category, nsfw: _nsfw);
      return;
    }
    if (isPinterestLink(url)) {
      setState(
        () => _error =
            'Paste a public Pinterest board or profile link, '
            'e.g. https://www.pinterest.com/user/board/ — pins, '
            'search pages and board sections have no RSS feed.',
      );
      return;
    }
    // A reddit.com subreddit link becomes its native Atom feed.
    final String? redditUrl = redditFeedUrl(url);
    if (redditUrl != null) {
      await _subscribe(redditUrl, _category, nsfw: _nsfw);
      return;
    }
    // A YouTube channel or playlist page URL becomes its
    // feed URL — @handle pages resolve by reading the page;
    // anything else is used as-is.
    url = await widget.client.youTubeFeedUrl(url) ?? url;
    await _subscribe(url, _category, nsfw: _nsfw);
  }

  /// Fetches the feed to confirm it parses, then subscribes
  /// with [category] — shared by the manual form, the fixed
  /// recommendations and the resolvers. A URL that is already
  /// subscribed shows the error instead of fetching.
  Future<void> _subscribe(
    String url,
    FeedCategory category, {
    bool nsfw = false,
  }) async {
    setState(() {
      _error = null;
      _busy = true;
    });
    if (await widget.repository.hasUrl(url)) {
      setState(() {
        _busy = false;
        _error = 'That feed is already subscribed.';
      });
      return;
    }
    try {
      final FeedParseResult result = await widget.client.fetchFeed(
        url,
        nsfw: nsfw,
      );
      final String? title = result.title?.trim();
      // Auto-mark on import when the feed already carries
      // NSFW-flagged items; the user can unmark afterwards.
      final bool effectiveNsfw = nsfw || result.items.any((item) => item.nsfw);
      await widget.repository.insert(
        FeedSubscription(
          url: url,
          title: title != null && title.isNotEmpty ? title : null,
          category: category,
          nsfw: effectiveNsfw,
        ),
      );
      await ContentMarks.instance.setElementNsfw(
        'feed-source:$url',
        effectiveNsfw,
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on FeedParseException catch (parseError) {
      setState(() {
        _busy = false;
        _error = parseError.message;
      });
    }
  }

  /// A fixed recommendation card: subscribe at once with its
  /// preset category (the feed is fetched first, like the
  /// manual form, so a dead recommendation shows its error).
  Future<void> _addRecommended(FeedRecommendation recommendation) async {
    // §695: the Newgrounds social feed is a virtual
    // subscription (session-personalized page, nothing to
    // fetch as RSS first) — subscribe it like SoFurry.
    if (isNewgroundsSocialFeedUrl(recommendation.url)) {
      await _subscribeVirtual(
        recommendation.url,
        _category,
        nsfw: _nsfw || recommendation.nsfw,
        title: recommendation.name,
      );
      return;
    }
    await _subscribe(
      recommendation.url,
      _category,
      nsfw: _nsfw || recommendation.nsfw,
    );
  }

  /// The FurAffinity card: it is not a URL feed, so it never goes
  /// through [_subscribe] (there is nothing to fetch). Signed in,
  /// it subscribes the virtual feed at once; signed out, it opens
  /// the sign-in flow instead — never a silent subscribe, never a
  /// silent failure — and re-checks when the flow returns, so a
  /// successful sign-in leaves the dialog open with the card
  /// ready to subscribe.
  Future<void> _addFurAffinity() async {
    if (_faSignedIn == true) {
      // §432 re-adding updates the existing subscription's
      // content choice instead of a dead "already subscribed".
      final List<FeedSubscription> existing = await widget.repository.all();
      for (final FeedSubscription feed in existing) {
        if (isFurAffinityFeedUrl(feed.url)) {
          await widget.repository.update(
            feed.copyWith(
              url: furAffinityFeedUrlFor(_faContent),
              category: _category,
              nsfw: _nsfw,
            ),
          );
          if (mounted) Navigator.of(context).pop(true);
          return;
        }
      }
      await _subscribeVirtual(
        furAffinityFeedUrlFor(_faContent),
        _category,
        nsfw: _nsfw,
      );
      return;
    }
    if (widget.onFurAffinitySignIn != null) {
      await widget.onFurAffinitySignIn!(context);
    } else {
      await openFurAffinitySignIn(context);
    }
    if (!mounted) return;
    final bool signedIn =
        widget.furAffinitySignedIn ?? await furAffinityFeedSignedIn(context);
    setState(() => _faSignedIn = signedIn);
  }

  /// Subscribes a virtual feed (no URL to fetch first): the
  /// "already subscribed" check and the insert, shared by the
  /// FurAffinity card. A fetch-based subscribe uses [_subscribe].
  Future<void> _subscribeVirtual(
    String url,
    FeedCategory category, {
    bool nsfw = false,
    String title = furAffinityFeedTitle,
  }) async {
    setState(() {
      _error = null;
      _busy = true;
    });
    if (await widget.repository.hasUrl(url)) {
      setState(() {
        _busy = false;
        _error = 'That feed is already subscribed.';
      });
      return;
    }
    await widget.repository.insert(
      FeedSubscription(url: url, title: title, category: category, nsfw: nsfw),
    );
    if (mounted) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _addFListGroups() async {
    final String? page = fListGroupUrlFromInput(_resolverController.text);
    if (page == null || parseFListThreadId(page) != null) {
      setState(
        () => _error = 'Enter an F-List group name or group/forum link.',
      );
      return;
    }
    await _subscribeVirtual(
      fListGroupsFeedUrl(page),
      _category,
      nsfw: true,
      title: context.tr('F-List Groups'),
    );
  }

  /// FANBOX is per profile (Okami 2026-12-11): its card
  /// takes a creator URL, `@creator` or bare creatorId;
  /// free text opens "Search Creators and tags"
  /// (creator.search/tag.search, HAR 2026-12-11).
  Future<void> _addFanbox() async {
    String? url = fanboxCreatorFeedUrlFromInput(_resolverController.text);
    if (url == null) {
      url = await showFanboxSearch(
        context,
        initialQuery: _resolverController.text,
      );
      if (url == null || !mounted) return;
    }
    await _subscribeVirtual(
      url,
      _category,
      nsfw: _nsfw,
      title: url == fanboxHomeFeedUrl
          ? '$fanboxFeedTitle home'
          : fanboxFeedTag(url) != null
          ? '$fanboxFeedTitle #${fanboxFeedTag(url)}'
          : '$fanboxFeedTitle @${fanboxFeedCreatorId(url)}',
    );
  }

  /// The open resolver's input: resolve it to a feed URL, then
  /// subscribe with the resolver's preset category. An input
  /// that resolves to nothing shows an error instead.
  Future<void> _addResolved() async {
    final FeedResolverRecommendation? resolver = _selectedResolver;
    if (resolver == null) return;
    final String input = _resolverController.text.trim();
    if (input.isEmpty) {
      setState(() => _error = 'Enter ${resolver.inputLabel.toLowerCase()}.');
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    final String? url = await resolver.resolve(widget.client, input);
    if (url == null) {
      setState(() {
        _busy = false;
        _error = resolver.kind == FeedResolverKind.telegram
            ? 'Enter a public channel name or t.me link, e.g. '
                  '@channelname (5-32 letters, numbers or underscores, '
                  'starting with a letter).'
            : 'Could not resolve that ${resolver.inputLabel.toLowerCase()} '
                  'to a feed.';
      });
      return;
    }
    await _subscribe(url, _category, nsfw: _nsfw);
  }

  void _selectSource(
    String source, {
    required FeedCategory category,
    FeedResolverRecommendation? resolver,
    bool nsfw = false,
  }) {
    setState(() {
      _selectedSource = source;
      _selectedResolver = resolver;
      _category = category;
      // §307: an adult recommendation presets the mark.
      if (nsfw) _nsfw = true;
      _error = null;
      _resolverController.clear();
    });
  }

  /// One fixed recommendation card plus its inline options
  /// when selected — shared by the topic lists and the
  /// §544/§545 itch.io/Newgrounds groups.
  List<Widget> _recommendedCardWidgets(FeedRecommendation recommendation) => [
    _RecommendationCard(
      icon: _feedCategoryIcon(recommendation.category),
      leading: recommendation.iconUrl == null
          ? null
          : SiteLinkFavicon(
              url: recommendation.iconUrl!,
              size: 24,
              fallbackIcon: _feedCategoryIcon(recommendation.category),
            ),
      title: recommendation.name,
      description: recommendation.description,
      note: recommendation.note,
      selected: _selectedSource == 'recommended:${recommendation.url}',
      onTap: _busy
          ? null
          : () => _selectSource(
              'recommended:${recommendation.url}',
              category: recommendation.category,
              nsfw: recommendation.nsfw,
            ),
    ),
    if (_selectedSource == 'recommended:${recommendation.url}')
      _sourceOptions(onAdd: () => _addRecommended(recommendation)),
  ];

  /// One resolver card plus its inline input when selected.
  List<Widget> _resolverCardWidgets(FeedResolverRecommendation resolver) => [
    _RecommendationCard(
      icon: _resolverIcon(resolver.kind),
      title: resolver.name,
      description: resolver.description,
      note: resolver.note,
      selected: _selectedResolver == resolver,
      onTap: _busy
          ? null
          : () => _selectSource(
              'resolver:${resolver.kind.name}',
              category: resolver.category,
              resolver: resolver,
            ),
    ),
    if (_selectedResolver == resolver)
      _sourceOptions(
        field: TextField(
          controller: _resolverController,
          decoration: InputDecoration(
            labelText: resolver.inputLabel,
            hintText: resolver.inputHint,
            border: const OutlineInputBorder(),
          ),
          autofocus: true,
          onSubmitted: (_) => _addResolved(),
        ),
        onAdd: _addResolved,
      ),
  ];

  /// Fixed recommendation cards for one topic, alphabetical.
  /// §544/§545: grouped itch.io/Newgrounds cards never also
  /// appear loose here.
  List<Widget> _recommendedCards(FeedTopic topic) {
    final List<FeedRecommendation> cards =
        recommendedFeeds
            .where((r) => r.topic == topic && !isGroupedFeedRecommendation(r))
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    return [
      for (final FeedRecommendation recommendation in cards)
        ..._recommendedCardWidgets(recommendation),
    ];
  }

  /// The inline form shown directly below the chosen source:
  /// its field (when it needs one), the NSFW mark, the category
  /// (starting at the source's preset) and its Add button.
  Widget _sourceOptions({
    Widget? field,
    Widget? extra,
    required VoidCallback? onAdd,
    String addLabel = 'Add',
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Bounded field height: inside the scrollable
          // dialog + ExpansionTile the FANBOX creator field
          // stretched into a huge grey blank covering the
          // screen (phone 2026-12-12). Every source field
          // is one line; cap it for all of them.
          if (field != null) ...[
            // Unique key: unkeyed, the field's EditableText
            // restored its scroll offset from the enclosing
            // ExpansionTile's PageStorage entry (a bool) and
            // threw building — in release that paints the
            // huge grey ErrorWidget blank under the card
            // (phone 2026-12-12, pixivFANBOX selected).
            SizedBox(
              height: 56,
              child: KeyedSubtree(
                key: ValueKey<String>(
                  'feed-source-field-${_selectedSource ?? ''}',
                ),
                child: field,
              ),
            ),
            const SizedBox(height: 4),
          ],
          if (extra != null) ...[extra, const SizedBox(height: 4)],
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('NSFW'),
            subtitle: Text(context.tr('Mark this feed as adult content.')),
            value: _nsfw,
            onChanged: _busy
                ? null
                : (value) => setState(() => _nsfw = value ?? false),
          ),
          const SizedBox(height: 4),
          FeedCategoryDropdown(
            value: _category,
            enabled: !_busy,
            outlined: true,
            keySuffix: _selectedSource ?? '',
            onChanged: (value) => setState(() => _category = value),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _busy ? null : onAdd,
              child: Text(addLabel),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    bool customHostsEnabled = false;
    try {
      customHostsEnabled = context.read<Settings>().customHostsEnabled.value;
    } on Object catch (_) {
      customHostsEnabled = false;
    }
    final bool showTailspaceFeedGroup =
        customHostsEnabled && _hasTailspaceIdentity == true;
    bool hideNsfw = false;
    try {
      hideNsfw = context.read<Settings>().hideNsfwPublished.value;
    } on Object catch (_) {
      hideNsfw = false;
    }
    return AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text(context.tr('Add a feed'))),
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: context.tr('Close'),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
      // Scrollable, not shrink-wrapped: 17 recommendation
      // cards plus the manual form do not fit a phone screen,
      // and a GridView inside an AlertDialog throws
      // RenderShrinkWrappingViewport. A plain Column of cards
      // scrolls inside the dialog instead.
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.tr('Recommended'), style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          // The FurAffinity feed first: a virtual feed, not a URL
          // one — its note says "Sign in to FurAffinity first"
          // until the account is signed in. Choosing any source
          // opens its field, NSFW mark, category and Add button
          // directly below that source's card.
          // Recommended organized by topic (Okami 2026-12-12):
          // the same categories as Accounts, accent headers,
          // alphabetical inside each topic.
          _FeedTopicHeader(FeedTopic.furry),
          _FeedSourceGroup(
            title: context.tr('FurAffinity Feeds'),
            icon: Icons.pets,
            initiallyExpanded: _selectedSource == 'furaffinity',
            children: [
              _RecommendationCard(
                icon: Icons.pets,
                title: furAffinityFeedRecommendation.name,
                description: furAffinityFeedRecommendation.description,
                note: _faSignedIn == true
                    ? furAffinityFeedRecommendation.note
                    : 'Sign in to FurAffinity first',
                selected: _selectedSource == 'furaffinity',
                onTap: _busy
                    ? null
                    : () => _selectSource(
                        'furaffinity',
                        category: furAffinityFeedRecommendation.category,
                      ),
              ),
              if (_selectedSource == 'furaffinity')
                _sourceOptions(
                  extra: _FurAffinityContentSelector(
                    value: _faContent,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _faContent = value),
                  ),
                  onAdd: _addFurAffinity,
                  addLabel: _faSignedIn == true ? 'Add' : 'Sign in',
                ),
            ],
          ),
          if (showTailspaceFeedGroup)
            _FeedSourceGroup(
              title: context.tr('Tailspace Feeds'),
              icon: Icons.auto_stories,
              initiallyExpanded: _selectedSource == 'tailspace',
              children: [
                _RecommendationCard(
                  icon: Icons.auto_stories,
                  title: context.tr('Tailspace feed'),
                  description:
                      'Personal feed from your manually added Tailspace '
                      'Custom Host (website session required).',
                  note: 'Custom Host only — not a preset',
                  selected: _selectedSource == 'tailspace',
                  onTap: _busy
                      ? null
                      : () => _selectSource(
                          'tailspace',
                          category: FeedCategory.general,
                        ),
                ),
                if (_selectedSource == 'tailspace')
                  _sourceOptions(
                    onAdd: () => _subscribeVirtual(
                      tailspaceFeedUrl,
                      _category,
                      nsfw: _nsfw,
                      title: tailspaceFeedTitle,
                    ),
                  ),
              ],
            ),
          _FeedSourceGroup(
            title: context.tr('SoFurry Feeds'),
            icon: Icons.pets,
            initiallyExpanded: _selectedSource?.startsWith('sofurry:') ?? false,
            children: [
              for (final SoFurryFeedVariant variant in soFurryFeedVariants) ...[
                _RecommendationCard(
                  icon: Icons.pets,
                  title: variant.title,
                  description: variant.description,
                  note:
                      'Website session required — personalized by your follows',
                  selected: _selectedSource == 'sofurry:${variant.id}',
                  onTap: _busy
                      ? null
                      : () => _selectSource(
                          'sofurry:${variant.id}',
                          category: FeedCategory.general,
                        ),
                ),
                if (_selectedSource == 'sofurry:${variant.id}')
                  _sourceOptions(
                    onAdd: () => _subscribeVirtual(
                      variant.url,
                      _category,
                      nsfw: _nsfw,
                      title: variant.title,
                    ),
                  ),
              ],
            ],
          ),
          ..._recommendedCards(FeedTopic.furry),
          _FeedTopicHeader(FeedTopic.brony),
          ..._recommendedCards(FeedTopic.brony),
          // §544: every itch.io feed together in one
          // collapsible group, like SoFurry — the fixed
          // browse/devlog feeds and the user/tag/project/
          // devlog resolvers, none loose elsewhere.
          _FeedTopicHeader(FeedTopic.commissionsShop),
          _FeedSourceGroup(
            title: context.tr('itch.io Feeds'),
            icon: Icons.sports_esports_outlined,
            initiallyExpanded:
                (_selectedResolver != null &&
                    isItchFeedResolver(_selectedResolver!)) ||
                recommendedFeeds
                    .where(isItchFeedRecommendation)
                    .any((r) => _selectedSource == 'recommended:${r.url}'),
            children: [
              for (final FeedRecommendation recommendation
                  in recommendedFeeds.where(isItchFeedRecommendation))
                ..._recommendedCardWidgets(recommendation),
              for (final FeedResolverRecommendation resolver
                  in feedResolverRecommendations.where(isItchFeedResolver))
                ..._resolverCardWidgets(resolver),
            ],
          ),
          if (!hideNsfw) ...[
            _FeedTopicHeader(FeedTopic.characters),
            _RecommendationCard(
              icon: Icons.forum_outlined,
              title: context.tr('F-List Groups'),
              description:
                  'Threads from one F-List group or forum, read with '
                  'your saved website session.',
              note: 'Adult directory — marked NSFW',
              selected: _selectedSource == 'flist-groups',
              onTap: _busy
                  ? null
                  : () => _selectSource(
                      'flist-groups',
                      category: FeedCategory.community,
                    ),
            ),
            if (_selectedSource == 'flist-groups')
              _sourceOptions(
                field: TextField(
                  controller: _resolverController,
                  decoration: const InputDecoration(
                    labelText: 'Group name or group/forum link',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _addFListGroups(),
                ),
                onAdd: _addFListGroups,
              ),
          ],
          _FeedTopicHeader(FeedTopic.general),
          _FeedSourceGroup(
            title: context.tr('DeviantArt Feeds'),
            icon: Icons.auto_stories,
            initiallyExpanded:
                _selectedSource?.startsWith('deviantart-') ?? false,
            children: [
              _RecommendationCard(
                icon: Icons.auto_stories,
                title: deviantArtEntriesFeedTitle,
                description:
                    'Journals and status updates from deviants you '
                    'follow on DeviantArt.',
                note: 'Read in the app with your DeviantArt sign-in — no RSS.',
                selected: _selectedSource == 'deviantart-entries',
                onTap: _busy
                    ? null
                    : () => _selectSource(
                        'deviantart-entries',
                        category: FeedCategory.general,
                      ),
              ),
              if (_selectedSource == 'deviantart-entries')
                _sourceOptions(
                  onAdd: () => _subscribeVirtual(
                    deviantArtEntriesFeedUrl,
                    _category,
                    nsfw: _nsfw,
                    title: deviantArtEntriesFeedTitle,
                  ),
                ),
              for (final ({
                    String id,
                    String url,
                    String title,
                    String description,
                  })
                  watch
                  in const [
                    (
                      id: 'deviantart-watch-all',
                      url: deviantArtWatchAllFeedUrl,
                      title: deviantArtWatchAllFeedTitle,
                      description:
                          'Deviations and entries from deviants you '
                          'follow on DeviantArt.',
                    ),
                    (
                      id: 'deviantart-deviations',
                      url: deviantArtDeviationsFeedUrl,
                      title: deviantArtDeviationsFeedTitle,
                      description:
                          'Deviations from deviants you follow on '
                          'DeviantArt.',
                    ),
                    (
                      id: 'deviantart-shop',
                      url: deviantArtShopFeedUrl,
                      title: deviantArtShopFeedTitle,
                      description:
                          'Subscription tiers from deviants you '
                          'follow on DeviantArt.',
                    ),
                    (
                      id: 'deviantart-exclusives',
                      url: deviantArtExclusivesFeedUrl,
                      title: deviantArtExclusivesFeedTitle,
                      description:
                          'Exclusives offered for sale by deviants '
                          'you follow on DeviantArt.',
                    ),
                    (
                      id: 'deviantart-originals',
                      url: deviantArtOriginalsFeedUrl,
                      title: deviantArtOriginalsFeedTitle,
                      description:
                          'Originals offered for sale by deviants '
                          'you follow on DeviantArt.',
                    ),
                    (
                      id: 'deviantart-crafts',
                      url: deviantArtCraftsFeedUrl,
                      title: deviantArtCraftsFeedTitle,
                      description:
                          'Crafts offered for sale by deviants '
                          'you follow on DeviantArt.',
                    ),
                    (
                      id: 'deviantart-merch',
                      url: deviantArtMerchFeedUrl,
                      title: deviantArtMerchFeedTitle,
                      description:
                          'Merch offered for sale by deviants '
                          'you follow on DeviantArt.',
                    ),
                    (
                      id: 'deviantart-premium-downloads',
                      url: deviantArtPremiumDownloadsFeedUrl,
                      title: deviantArtPremiumDownloadsFeedTitle,
                      description:
                          'Premium downloads offered for sale by '
                          'deviants you follow on DeviantArt.',
                    ),
                    (
                      id: 'deviantart-journals',
                      url: deviantArtJournalsFeedUrl,
                      title: deviantArtJournalsFeedTitle,
                      description:
                          'Journals from deviants you follow on '
                          'DeviantArt.',
                    ),
                    (
                      id: 'deviantart-status',
                      url: deviantArtStatusFeedUrl,
                      title: deviantArtStatusFeedTitle,
                      description:
                          'Status updates from deviants you follow '
                          'on DeviantArt.',
                    ),
                    (
                      id: 'deviantart-grouped-artist',
                      url: deviantArtGroupedArtistFeedUrl,
                      title: deviantArtGroupedArtistFeedTitle,
                      description:
                          'Deviations from deviants you follow on '
                          'DeviantArt, grouped by artist.',
                    ),
                    (
                      id: 'deviantart-group-deviations',
                      url: deviantArtGroupDeviationsFeedUrl,
                      title: deviantArtGroupDeviationsFeedTitle,
                      description:
                          'Group deviations from your DeviantArt '
                          'followed feed.',
                    ),
                  ]) ...[
                _RecommendationCard(
                  icon: Icons.auto_stories,
                  title: watch.title,
                  description: watch.description,
                  note:
                      'Read in the app with your DeviantArt sign-in — no RSS.',
                  selected: _selectedSource == watch.id,
                  onTap: _busy
                      ? null
                      : () => _selectSource(
                          watch.id,
                          category: FeedCategory.general,
                        ),
                ),
                if (_selectedSource == watch.id)
                  _sourceOptions(
                    onAdd: () => _subscribeVirtual(
                      watch.url,
                      _category,
                      nsfw: _nsfw,
                      title: watch.title,
                    ),
                  ),
              ],
            ],
          ),
          _FeedSourceGroup(
            title: context.tr('Pixiv Feeds'),
            icon: Icons.auto_stories,
            initiallyExpanded:
                (_selectedSource?.startsWith('pixiv:') ?? false) ||
                _selectedSource == 'pixivision' ||
                _selectedSource == 'pixivision-en' ||
                _selectedSource == 'pixivision-interview' ||
                _selectedSource == 'pixivision-illustration' ||
                _selectedSource == 'pixivision-manga' ||
                _selectedSource == 'pixivision-novels' ||
                _selectedSource == 'pixivision-how-to-draw' ||
                _selectedSource == 'pixivision-draw-step-by-step' ||
                _selectedSource == 'pixivision-textures' ||
                _selectedSource == 'pixivision-column' ||
                _selectedSource == 'pixivision-news' ||
                _selectedSource == 'fanbox',
            children: [
              for (final PixivFeedVariant variant in pixivFeedVariants) ...[
                _RecommendationCard(
                  icon: Icons.auto_stories,
                  title: variant.title,
                  description: variant.description,
                  note: 'Website session required — personalized feed',
                  selected: _selectedSource == 'pixiv:${variant.id}',
                  onTap: _busy
                      ? null
                      : () => _selectSource(
                          'pixiv:${variant.id}',
                          category: FeedCategory.general,
                        ),
                ),
                if (_selectedSource == 'pixiv:${variant.id}')
                  _sourceOptions(
                    onAdd: () => _subscribeVirtual(
                      variant.url,
                      _category,
                      nsfw: _nsfw,
                      title: variant.title,
                    ),
                  ),
              ],
              _RecommendationCard(
                icon: Icons.auto_stories,
                title: pixivisionFeedTitle,
                description:
                    'pixivision: Pixiv editorial features and '
                    'illustration articles (Japanese).',
                note: 'Public RSS — no sign-in needed',
                selected: _selectedSource == 'pixivision',
                onTap: _busy
                    ? null
                    : () => _selectSource(
                        'pixivision',
                        category: FeedCategory.general,
                      ),
              ),
              if (_selectedSource == 'pixivision')
                _sourceOptions(
                  onAdd: () =>
                      _subscribe(pixivisionFeedUrl, _category, nsfw: _nsfw),
                ),
              _RecommendationCard(
                icon: Icons.auto_stories,
                title: pixivisionEnFeedTitle,
                description:
                    'pixivision: Pixiv editorial features and '
                    'illustration articles (English).',
                note: 'Public RSS — no sign-in needed',
                selected: _selectedSource == 'pixivision-en',
                onTap: _busy
                    ? null
                    : () => _selectSource(
                        'pixivision-en',
                        category: FeedCategory.general,
                      ),
              ),
              if (_selectedSource == 'pixivision-en')
                _sourceOptions(
                  onAdd: () =>
                      _subscribe(pixivisionEnFeedUrl, _category, nsfw: _nsfw),
                ),
              _RecommendationCard(
                icon: Icons.auto_stories,
                title: pixivisionInterviewFeedTitle,
                description:
                    'pixivision Interviews: conversations with '
                    'popular creators (English).',
                note: 'Public RSS — no sign-in needed',
                selected: _selectedSource == 'pixivision-interview',
                onTap: _busy
                    ? null
                    : () => _selectSource(
                        'pixivision-interview',
                        category: FeedCategory.general,
                      ),
              ),
              if (_selectedSource == 'pixivision-interview')
                _sourceOptions(
                  onAdd: () => _subscribe(
                    pixivisionInterviewFeedUrl,
                    _category,
                    nsfw: _nsfw,
                  ),
                ),
              _RecommendationCard(
                icon: Icons.auto_stories,
                title: pixivisionIllustrationFeedTitle,
                description:
                    'pixivision Illustrations: themed illustration collections (English).',
                note: 'Public RSS — no sign-in needed',
                selected: _selectedSource == 'pixivision-illustration',
                onTap: _busy
                    ? null
                    : () => _selectSource(
                        'pixivision-illustration',
                        category: FeedCategory.general,
                      ),
              ),
              if (_selectedSource == 'pixivision-illustration')
                _sourceOptions(
                  onAdd: () => _subscribe(
                    pixivisionIllustrationFeedUrl,
                    _category,
                    nsfw: _nsfw,
                  ),
                ),
              _RecommendationCard(
                icon: Icons.auto_stories,
                title: pixivisionMangaFeedTitle,
                description:
                    'pixivision Manga: manga recommendations and features (English).',
                note: 'Public RSS — no sign-in needed',
                selected: _selectedSource == 'pixivision-manga',
                onTap: _busy
                    ? null
                    : () => _selectSource(
                        'pixivision-manga',
                        category: FeedCategory.general,
                      ),
              ),
              if (_selectedSource == 'pixivision-manga')
                _sourceOptions(
                  onAdd: () => _subscribe(
                    pixivisionMangaFeedUrl,
                    _category,
                    nsfw: _nsfw,
                  ),
                ),
              _RecommendationCard(
                icon: Icons.auto_stories,
                title: pixivisionNovelsFeedTitle,
                description:
                    'pixivision Novels: recommended web novels '
                    'and novel materials (English).',
                note: 'Public RSS — no sign-in needed',
                selected: _selectedSource == 'pixivision-novels',
                onTap: _busy
                    ? null
                    : () => _selectSource(
                        'pixivision-novels',
                        category: FeedCategory.general,
                      ),
              ),
              if (_selectedSource == 'pixivision-novels')
                _sourceOptions(
                  onAdd: () => _subscribe(
                    pixivisionNovelsFeedUrl,
                    _category,
                    nsfw: _nsfw,
                  ),
                ),
              _RecommendationCard(
                icon: Icons.auto_stories,
                title: pixivisionHowToDrawFeedTitle,
                description:
                    'pixivision How to Draw: illustration tutorials and guides (English).',
                note: 'Public RSS — no sign-in needed',
                selected: _selectedSource == 'pixivision-how-to-draw',
                onTap: _busy
                    ? null
                    : () => _selectSource(
                        'pixivision-how-to-draw',
                        category: FeedCategory.general,
                      ),
              ),
              if (_selectedSource == 'pixivision-how-to-draw')
                _sourceOptions(
                  onAdd: () => _subscribe(
                    pixivisionHowToDrawFeedUrl,
                    _category,
                    nsfw: _nsfw,
                  ),
                ),
              _RecommendationCard(
                icon: Icons.auto_stories,
                title: pixivisionDrawStepByStepFeedTitle,
                description:
                    'pixivision Draw Step by Step: behind-the-art making-ofs (English).',
                note: 'Public RSS — no sign-in needed',
                selected: _selectedSource == 'pixivision-draw-step-by-step',
                onTap: _busy
                    ? null
                    : () => _selectSource(
                        'pixivision-draw-step-by-step',
                        category: FeedCategory.general,
                      ),
              ),
              if (_selectedSource == 'pixivision-draw-step-by-step')
                _sourceOptions(
                  onAdd: () => _subscribe(
                    pixivisionDrawStepByStepFeedUrl,
                    _category,
                    nsfw: _nsfw,
                  ),
                ),
              _RecommendationCard(
                icon: Icons.auto_stories,
                title: pixivisionTexturesFeedTitle,
                description:
                    'pixivision Textures: free materials and assets for your art (English).',
                note: 'Public RSS — no sign-in needed',
                selected: _selectedSource == 'pixivision-textures',
                onTap: _busy
                    ? null
                    : () => _selectSource(
                        'pixivision-textures',
                        category: FeedCategory.general,
                      ),
              ),
              if (_selectedSource == 'pixivision-textures')
                _sourceOptions(
                  onAdd: () => _subscribe(
                    pixivisionTexturesFeedUrl,
                    _category,
                    nsfw: _nsfw,
                  ),
                ),
              _RecommendationCard(
                icon: Icons.auto_stories,
                title: pixivisionColumnFeedTitle,
                description:
                    'pixivision Columns: the world of pixiv and its creative community (English).',
                note: 'Public RSS — no sign-in needed',
                selected: _selectedSource == 'pixivision-column',
                onTap: _busy
                    ? null
                    : () => _selectSource(
                        'pixivision-column',
                        category: FeedCategory.general,
                      ),
              ),
              if (_selectedSource == 'pixivision-column')
                _sourceOptions(
                  onAdd: () => _subscribe(
                    pixivisionColumnFeedUrl,
                    _category,
                    nsfw: _nsfw,
                  ),
                ),
              _RecommendationCard(
                icon: Icons.auto_stories,
                title: pixivisionNewsFeedTitle,
                description:
                    'pixivision News: fresh news from the pixiv creative community (English).',
                note: 'Public RSS — no sign-in needed',
                selected: _selectedSource == 'pixivision-news',
                onTap: _busy
                    ? null
                    : () => _selectSource(
                        'pixivision-news',
                        category: FeedCategory.general,
                      ),
              ),
              if (_selectedSource == 'pixivision-news')
                _sourceOptions(
                  onAdd: () =>
                      _subscribe(pixivisionNewsFeedUrl, _category, nsfw: _nsfw),
                ),
              _RecommendationCard(
                icon: Icons.auto_stories,
                title: fanboxFeedTitle,
                description:
                    'pixivFANBOX is per profile: enter a '
                    'creator URL (fanbox.cc/@creator), '
                    '@creator or creatorId for their public '
                    'posts, or search creators and tags. '
                    'Supporters-only posts stay on FANBOX.',
                note: 'Public creator posts — paywall respected',
                selected: _selectedSource == 'fanbox',
                onTap: _busy
                    ? null
                    : () => _selectSource(
                        'fanbox',
                        category: FeedCategory.general,
                      ),
              ),
              if (_selectedSource == 'fanbox')
                _sourceOptions(
                  field: TextField(
                    controller: _resolverController,
                    decoration: const InputDecoration(
                      labelText: 'Creator URL, @creator or creatorId',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _addFanbox(),
                  ),
                  onAdd: _addFanbox,
                ),
            ],
          ),
          // §545: every Newgrounds feed together in one
          // collapsible group, like SoFurry — none loose in
          // the General list below.
          _FeedSourceGroup(
            title: context.tr('Newgrounds Feeds'),
            icon: Icons.sports_esports_outlined,
            initiallyExpanded: recommendedFeeds
                .where(isNewgroundsFeedRecommendation)
                .any((r) => _selectedSource == 'recommended:${r.url}'),
            children: [
              for (final FeedRecommendation recommendation
                  in recommendedFeeds.where(isNewgroundsFeedRecommendation))
                ..._recommendedCardWidgets(recommendation),
            ],
          ),
          ..._recommendedCards(FeedTopic.general),
          const SizedBox(height: 16),
          Text(context.tr('More sources'), style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            context.tr('Tap one, enter a name, and the app finds its feed.'),
          ),
          const SizedBox(height: 8),
          // §544: itch.io resolvers live in their group
          // above, never loose here too.
          for (final FeedResolverRecommendation resolver
              in feedResolverRecommendations.where(
                (resolver) => !isItchFeedResolver(resolver),
              ))
            ..._resolverCardWidgets(resolver),
          _RecommendationCard(
            icon: Icons.rss_feed,
            title: context.tr('Add a custom feed'),
            description:
                'Paste a feed URL. Supports RSS 2.0, Atom, '
                'RDF (RSS 1.0), JSON Feed and a site journal '
                'page/JSON.',
            note: null,
            selected: _selectedSource == 'custom',
            onTap: _busy
                ? null
                : () => _selectSource('custom', category: FeedCategory.general),
          ),
          if (_selectedSource == 'custom')
            _sourceOptions(
              field: TextField(
                controller: _urlController,
                decoration: const InputDecoration(
                  labelText: 'Feed URL',
                  hintText: 'https://www.flayrah.com/rss.xml',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
                autofocus: widget.initialUrl.trim().isEmpty,
                onSubmitted: (_) => _add(),
              ),
              onAdd: _add,
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(context.tr('Cancel')),
        ),
      ],
    );
  }
}

/// The icon for a fixed recommendation, by its preset
/// category — the same shape as the Gallery source presets
/// (one icon per entry, no per-source artwork).
IconData _feedCategoryIcon(FeedCategory category) =>
    feedCategoryIconData(category);

/// The icon for a resolver card, by what it resolves.
IconData _resolverIcon(FeedResolverKind kind) => switch (kind) {
  FeedResolverKind.telegram => Icons.telegram,
  FeedResolverKind.youTube => Icons.ondemand_video,
  FeedResolverKind.instagram => Icons.camera_alt_outlined,
  FeedResolverKind.tumblr => Icons.text_fields,
  FeedResolverKind.patreon => Icons.favorite_outline,
  FeedResolverKind.internetArchive => Icons.archive_outlined,
  FeedResolverKind.spotify => Icons.podcasts_outlined,
  FeedResolverKind.soundCloud => Icons.audiotrack,
  FeedResolverKind.reddit => Icons.forum_outlined,
  FeedResolverKind.pinterest => Icons.push_pin_outlined,
  FeedResolverKind.itchUser => Icons.person_outline,
  FeedResolverKind.itchTag => Icons.sell_outlined,
  FeedResolverKind.itchProject => Icons.sports_esports_outlined,
  FeedResolverKind.itchDevlogs => Icons.article_outlined,
};

/// Topic header in the add-feed Recommended list, in the
/// theme accent (Okami 2026-12-12).
class _FeedTopicHeader extends StatelessWidget {
  const _FeedTopicHeader(this.topic);

  final FeedTopic topic;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Text(
        topic.label,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

/// One collapsible source group in the add-feed dialog
/// (FurAffinity / Tailspace / DeviantArt / SoFurry feeds), so
/// the recommendation list does not grow unbounded. The cards
/// and their inline NSFW/category/Add options live inside the
/// group unchanged; nothing is duplicated outside it.
class _FeedSourceGroup extends StatelessWidget {
  const _FeedSourceGroup({
    required this.title,
    required this.icon,
    required this.initiallyExpanded,
    required this.children,
  });

  final String title;

  final IconData icon;

  final bool initiallyExpanded;

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        // No PageStorageKey: its stored bool expanded-state
        // poisoned descendant TextFields' scroll restoration
        // (bool cast to double, grey ErrorWidget blank on
        // the phone). Element identity keeps expansion.
        key: ValueKey<String>('feed-source-group:$title'),
        leading: Icon(icon),
        title: Text(title),
        initiallyExpanded: initiallyExpanded,
        shape: const Border(),
        collapsedShape: const Border(),
        childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        children: children,
      ),
    );
  }
}

/// One recommendation card in the add-feed dialog: icon, name,
/// short description and, when present, a note line (recency
/// or format caveat). A selected resolver card shows a check
/// so the open input row below reads as belonging to it.
class _RecommendationCard extends StatelessWidget {
  const _RecommendationCard({
    required this.icon,
    this.leading,
    required this.title,
    required this.description,
    required this.note,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;

  /// §1427: site favicon leading, when the preset has one;
  /// null keeps the category [icon].
  final Widget? leading;

  final String title;

  final String description;

  final String? note;

  final bool selected;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String? note = this.note;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: selected ? theme.colorScheme.primaryContainer : null,
      child: ListTile(
        leading: leading ?? Icon(icon),
        title: Text(title),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(description),
            if (note != null) Text(note, style: theme.textTheme.bodySmall),
          ],
        ),
        trailing: selected ? const Icon(Icons.check) : const Icon(Icons.add),
        onTap: onTap,
      ),
    );
  }
}

/// The saved Telegram channels sheet: each channel with its
/// NSFW mark and a delete button, tap to filter the Feeds
/// stream to it, plus Add channel. Starts empty — no channel
/// is invented or preloaded.
class _TelegramChannelsSheet extends StatefulWidget {
  const _TelegramChannelsSheet({
    required this.repository,
    required this.client,
    required this.onPick,
  });

  final FeedRepository repository;
  final FeedClient client;
  final void Function(FeedSubscription feed) onPick;

  @override
  State<_TelegramChannelsSheet> createState() => _TelegramChannelsSheetState();
}

class _TelegramChannelsSheetState extends State<_TelegramChannelsSheet> {
  List<FeedSubscription> _channels = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final List<FeedSubscription> feeds = await widget.repository.all();
      if (!mounted) return;
      setState(() {
        _channels = feeds.where((feed) => isTelegramFeedUrl(feed.url)).toList();
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load the saved channels: $error';
      });
    }
  }

  Future<void> _remove(FeedSubscription feed) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.delete(feed.id!);
      await _reload();
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not remove the channel: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final ({String channel, bool nsfw})? added =
        await showDialog<({String channel, bool nsfw})>(
          context: context,
          builder: (context) => const _AddTelegramChannelDialog(),
        );
    if (added == null || !mounted) return;
    final String url = 'https://t.me/s/${added.channel}';
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (await widget.repository.hasUrl(url)) {
        setState(
          () => _error = 'Telegram channel @${added.channel} is already saved.',
        );
        return;
      }
      // Fetch the guest preview first: a private/restricted/
      // nonexistent channel shows its exact error here instead
      // of being saved as a dead feed.
      final FeedParseResult result = await widget.client.fetchFeed(
        url,
        nsfw: added.nsfw,
      );
      final String? title = result.title?.trim();
      await widget.repository.insert(
        FeedSubscription(
          url: url,
          title: title != null && title.isNotEmpty
              ? title
              : '@${added.channel}',
          nsfw: added.nsfw,
        ),
      );
      await _reload();
    } on FeedParseException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not add the channel: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SourceMenuSheet(
      title: context.tr('Telegram channels'),
      children: [
        const GlobalContentSwitches(showAi: false),
        const Divider(),
        if (_loading)
          const Center(child: HexagonalLoadingIndicator())
        else if (_channels.isEmpty)
          ListTile(
            leading: Icon(Icons.telegram),
            title: Text(context.tr('No Telegram channels yet')),
            subtitle: Text(
              context.tr(
                'Add a public channel to read it here as guest — no account needed.',
              ),
            ),
          )
        else
          for (final FeedSubscription feed in _channels)
            ListTile(
              leading: const Icon(Icons.telegram),
              title: Text(feed.displayTitle),
              subtitle: Text(
                '@${telegramChannelFromFeedUrl(feed.url)}'
                '${feed.nsfw ? ' • NSFW' : ''}',
              ),
              trailing: IconButton(
                icon: const Icon(Icons.delete),
                tooltip: 'Remove @${telegramChannelFromFeedUrl(feed.url)}',
                onPressed: _busy ? null : () => _remove(feed),
              ),
              onTap: _busy
                  ? null
                  : () {
                      widget.onPick(feed);
                      Navigator.of(context).pop();
                    },
            ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (_busy) const LinearProgressIndicator(),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.add),
          title: Text(context.tr('Add Telegram channel')),
          onTap: _busy ? null : _add,
        ),
      ],
    );
  }
}

/// Add-a-Telegram-channel dialog: channel name/link plus the
/// optional NSFW checkbox, with exact validation in-dialog.
class _AddTelegramChannelDialog extends StatefulWidget {
  const _AddTelegramChannelDialog();

  @override
  State<_AddTelegramChannelDialog> createState() =>
      _AddTelegramChannelDialogState();
}

class _AddTelegramChannelDialogState extends State<_AddTelegramChannelDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _nsfw = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String? channel = normalizeTelegramChannel(_controller.text);
    if (channel == null) {
      setState(
        () => _error =
            'Enter a public channel name or t.me link, e.g. '
            '@channelname (5-32 letters, numbers or underscores, '
            'starting with a letter).',
      );
      return;
    }
    Navigator.of(context).pop((channel: channel, nsfw: _nsfw));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Add Telegram channel')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Channel name or t.me link',
              hintText: '@channelname',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _submit(),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('NSFW'),
            subtitle: Text(context.tr('Mark this feed as adult content.')),
            value: _nsfw,
            onChanged: (value) => setState(() => _nsfw = value ?? false),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(onPressed: _submit, child: Text(context.tr('Add'))),
      ],
    );
  }
}
