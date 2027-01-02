import 'package:dio/dio.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:flutter/material.dart';

/// Whether the app can add/remove a server-side favorite on
/// [host]. Read-only sources (including Commissions.gg and the
/// other Custom Host galleries) must not show a like button that
/// can only fail; Tailspace is the Custom Host exception because
/// its like/save toggle is implemented. F-List's heart is the
/// character bookmark (Okami, 2026-12-11 — no separate Bookmark
/// button, but the heart itself must show). WildDream's heart
/// is its favorite toggle (website session; guest taps get
/// the sign-in hint instead of a silent failure).
bool supportsPostFavorite(String host, {Map<String, String>? headers}) =>
    // §289: Komga has no like equivalent.
    !isKomgaIdentity(headers) &&
    // §720: MangaDex has no likes (Okami 2026-12-19);
    // the heart slot is the Library Status button and
    // Bookmarks stays. Supersedes the §697 heart=follow.
    !isMangaDexHost(host) &&
    !isTwitterHost(host) &&
    !isYerfHost(host) &&
    // §678: Yerf VCL's API only reads; no heart to fail.
    !isYerfVclHost(host) &&
    // §679: IWIFTP file archive is read-only guest.
    !isIwiftpHost(host) &&
    // §870: Pawchive heart = account favourite write
    // (HAR favourite-post POST/DELETE 204); guest taps
    // get the sign-in hint, tile bubble is session-only.
    // §694: ToonKotsu reads are read-only; no heart.
    !isToonkotsuHost(host) &&
    // §1014: nhentai heart = account favourite (HAR
    // POST/DELETE favorite); guest taps get the
    // sign-in hint, tile bubble is session-only.
    // §993/§1007: read-only archives; no heart,
    // Bookmarks.
    !isVerComicsPornoHost(host) &&
    !isVerMangaPornoHost(host) &&
    // §1188: Nyiff guest-only, no favourite on the
    // site; no heart, Bookmarks.
    !isNyiffHost(host) &&
    // §1280: LionWebsite guest-only, no heart.
    !isLionWebsiteHost(host) &&
    // §1280: Yiff Party guest-only, no heart
    // (upvote is the site vote, Bookmarks save).
    !isYiffPartyHost(host) &&
    // §1062: TMOHentai heart = the account Favorito
    // status toggle the detail itself serves
    // (Okami 2026-12-25 23:19 CST: «no muestra los
    // corazones»); guest taps get the sign-in hint,
    // tile bubble is session-only. Read-only manga
    // sibling HentaiDB (§1054) stays heartless:
    // Bookmarks.
    // §1214 enmienda: BatCave heart = the favourite
    // toggle the comic page itself serves, clicked
    // in the seeded hidden page (Okami 2026-12-30:
    // «no tiene likes»); guest taps get the sign-in
    // hint, tile bubble is session-only.
    // §1213: Comix heart = the site's library toggle
    // in the seeded hidden detail page (Okami
    // 2026-12-30: «En comix tampoco sirve el like y
    // favoritos»); guest taps get the sign-in hint,
    // tile bubble is session-only.
    !isHentaiDbHost(host) &&
    // §1097: Hanimu manga has no account
    // favourite/like (HAR); no heart, Bookmarks.
    !isHanimuHost(host) &&
    // §814: Hanime community images have no like on the
    // site (the card only links the full image, HAR
    // hanime-gallery); the heart fell through to the
    // Danbooru /favorites.json route and could only fail
    // («Failed to add Post #… to favorites», Okami
    // 2026-12-20 14:30 CST). No local like either (§800):
    // Bookmarks is the way to keep one.
    !isHanimeHost(host) &&
    // §1204 HAR (Okami 2026-12-30): Picarto artwork
    // heart = likeArtwork toggle on the account,
    // confirmed by the site; guest taps get the
    // sign-in hint, tile bubble is session-only.
    // Supersedes §1028 (no route was verified then).
    // §938: Newgrounds heart = 5-star vote on the
    // account (Okami 2026-12-23 20:14 CST), submitted
    // through the form the work page serves; the
    // separate site fave is not the heart.
    // §1433 (Okami 2027-01-01 21:23 CST Android,
    // build §1407–§1432, Home OAuth cargado: «Aun
    // no tiene like tumblr»): the account like was
    // wired (§978 website, §1304/§1408 OAuth) but
    // this gate still excluded Tumblr, so no heart
    // ever rendered in tile/detail/FAB — only the
    // bookmark in Okami's capture. Heart = account
    // like; guest taps get the sign-in hint, tile
    // bubble is session-only (OAuth or website).
    // §965: PawPalz heart = account like (HAR
    // like/unlike POST/DELETE /api/v1/like).
    !isRedditHost(host) &&
    !isAnthroArtHost(host) &&
    // §687 Kurosearch heart = local favourite, shown.
    !isFursuitDbHost(host) &&
    !isFurPicHost(host) &&
    // §278: a user JSON gallery with a declared like
    // endpoint is not read-only for the heart.
    (!isCustomHostGalleryHost(host) ||
        jsonGalleryLikesEnabled(host) ||
        // §286: EH/EX heart = gallery Favorites.
        isEhentaiFamilyHost(host));

/// §616: whether a like button may render at all.
/// Synthetic Multimedia/Downloads posts (FurryAPI etc.),
/// Creator locals and read-only sources cannot be liked:
/// no heart and no empty FAB circle either.
bool canShowFavoriteButton(BuildContext context) {
  // §879: a synthetic Streaming detail whose origin
  // like syncs with the account shows its heart
  // inside the video, not only on list cards.
  if (MultimediaDetailScope.onToggleOriginLikeOf(context) != null) {
    return true;
  }
  if (MultimediaDetailScope.isSynthetic(context)) return false;
  final CreatorDetailData? creator = CreatorDetailScope.of(context);
  if (creator != null && (!creator.publishedLink || !creator.clientMatches)) {
    return false;
  }
  final Client client = context.read<Client>();
  return supportsPostFavorite(
    client.identity.host,
    headers: client.identity.headers,
  );
}

/// §638: whether [client]'s exact account can actually sync
/// a like right now. Tile bubbles only show with a real
/// session (never an empty circle for guests); the detail
/// keeps its sign-in hints.
bool postFavoriteSessionReady(Client client) {
  final Identity identity = client.identity;
  final String host = identity.host;
  final Map<String, String>? headers = identity.headers;
  // §870: Pawchive sign-in is the website session; a
  // saved session may carry no username.
  if (isPawchiveHost(host)) return hasPawchiveSession(headers);
  // §965: PawPalz like rides the website session.
  if (isPawpalzHost(host)) return hasCustomHostSession(headers);
  // §1014: nhentai favourite rides the website session.
  if (isNhentaiHost(host)) {
    return hasCustomHostSession(headers) &&
        (identity.username?.trim().isNotEmpty ?? false) &&
        identity.username?.trim().toLowerCase() != 'anonymous';
  }
  // §1062: TMOHentai Favorito rides the website
  // session, which may carry no username.
  if (isTmoHentaiHost(host)) return hasCustomHostSession(headers);
  // §1213: Comix library heart rides the website
  // session, which may carry no username.
  if (isComixHost(host)) return hasCustomHostSession(headers);
  // §1214 enmienda: BatCave favourite rides the
  // website session, which may carry no username.
  if (isBatCaveHost(host)) return hasCustomHostSession(headers);
  // §938: Newgrounds vote rides the website session,
  // which may carry no username.
  if (isNewgroundsHost(host)) return newgroundsHasSessionCookie(headers);
  // §1204: Picarto like rides the website session,
  // which may carry no username.
  if (isPicartoHost(host)) return hasPicartoSession(headers);
  // §1433: Tumblr like rides OAuth (consumer key)
  // or the website session, either may carry no
  // username on this identity.
  if (isTumblrHost(host)) {
    return hasTumblrOAuth(headers) || hasCustomHostSession(headers);
  }
  // §1198: BOOTH heart rides its website session,
  // which may live in Web Storage and carry no
  // username; check before the username gate.
  if (isBoothHost(host)) {
    return hasPixivFamilySession(headers, host) ||
        hasCustomHostSession(headers);
  }
  if ((identity.username?.trim().isEmpty ?? true)) return false;
  if (isSoFurryHost(host)) return hasSoFurryWebsiteSession(headers);
  if (isTailspaceHost(host) || isEhentaiFamilyHost(host)) {
    return hasCustomHostSession(headers);
  }
  if (isWildDreamHost(host)) return hasWildDreamSession(headers);
  if (isBlueskyHost(host)) return blueskySessionFromHeaders(headers) != null;
  if (isPixivHost(host)) return hasPixivSession(headers);
  if (isFurAffinityHost(host)) return hasFurAffinitySession(headers);
  if (isDeviantArtHost(host)) return hasDeviantArtSession(headers);
  if (isItakuHost(host)) return hasItakuSession(headers);
  if (isFListHost(host)) return hasFListSession(headers);
  if (isPhilomenaHost(host)) return hasPhilomenaWebSession(headers);
  if (isWeasylHost(host)) {
    return hasWeasylSession(headers) || headers?['authorization'] != null;
  }
  if (isInkbunnyHost(host)) {
    return inkbunnySidFromHeaders(headers) != null;
  }
  // §687 local Kurosearch favourites need only the pair.
  if (isRule34Host(host)) return true;
  if (isItchHost(host)) return itchApiKey(headers) != null;
  final JsonGallerySpec? spec = jsonGallerySpecForHost(host);
  if (spec != null && spec.needsSignIn) {
    return jsonGallerySignedIn(spec, headers);
  }
  return identitySessionIssue(identity) != IdentitySessionIssue.missing;
}

/// §638: Gallery tile like bubble gate — source permits a
/// like AND the exact account has its session.
bool canShowTileFavorite(Client client) =>
    supportsPostFavorite(
      client.identity.host,
      headers: client.identity.headers,
    ) &&
    postFavoriteSessionReady(client);

/// §815 (Okami 2026-12-20 14:31 CST): hosts whose heart
/// tap is blocked as read-only. Rule34/Kurosearch is NOT
/// one: its heart is the local Kurosearch favourite
/// (§687, wired in the client), but it sat in this guard
/// and the message fell through to the anthro.art
/// default — «anthro.art favorites need an account» on
/// Kurosearch, and no like. Hanime (§814) never reaches
/// here: supportsPostFavorite hides its heart entirely.
bool favoriteTapBlockedReadOnly(String host) =>
    isAnthroArtHost(host) ||
    isFursuitDbHost(host) ||
    (isReadOnlyCustomHostGalleryHost(host) &&
        !jsonGalleryLikesEnabled(host) &&
        !isEhentaiFamilyHost(host));

class LikeDisplay extends StatelessWidget {
  const LikeDisplay({super.key, required this.post});

  final Post post;

  bool _liked(BuildContext context) {
    final Client? client = context.read<Client?>();
    if (client == null) return post.isFavorited;
    return PostFavoriteState.instance.liked(
          host: client.identity.host,
          username: client.identity.username,
          postId: post.id,
        ) ??
        post.isFavorited;
  }

  @override
  Widget build(BuildContext context) {
    // §650: shared like state (bar/tile/detail in sync).
    return ValueListenableBuilder<int>(
      valueListenable: PostFavoriteState.instance.version,
      builder: (context, _, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    // §879: synthetic with an origin like shows the
    // heart state row (no invented count/vote).
    final ValueNotifier<bool>? originLiked =
        MultimediaDetailScope.originLikedOf(context);
    if (MultimediaDetailScope.isSynthetic(context) &&
        MultimediaDetailScope.onToggleOriginLikeOf(context) != null &&
        originLiked != null) {
      return Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: originLiked,
                builder: (context, liked, _) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(
                    liked ? Icons.favorite : Icons.favorite_border,
                    color: liked
                        ? Colors.pinkAccent
                        : IconTheme.of(context).color,
                  ),
                ),
              ),
            ],
          ),
          const Divider(),
        ],
      );
    }
    // §405 synthetic Multimedia post: no server like/vote.
    if (MultimediaDetailScope.isSynthetic(context)) {
      return const SizedBox.shrink();
    }
    // §409 Creator: likes/dislikes only for an element with
    // a published post link, never for a manual local file.
    final CreatorDetailData? creator = CreatorDetailScope.of(context);
    if (creator != null && !creator.publishedLink) {
      return const SizedBox.shrink();
    }
    if (creator != null && !creator.clientMatches) {
      // The published post is known but its source is not
      // the client in scope: show its numbers read-only
      // instead of voting on the wrong source.
      return Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text('${post.score}'),
              ),
              Row(
                children: [
                  Text(post.favCount.toString()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(
                      // §649: outline until liked, filled only
                      // when liked (like the bookmark).
                      _liked(context) ? Icons.favorite : Icons.favorite_border,
                      color: _liked(context)
                          ? Colors.pinkAccent
                          : IconTheme.of(context).color,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const Divider(),
        ],
      );
    }
    final client = context.watch<Client>();
    final messenger = ScaffoldMessenger.of(context);
    // FurAffinity, Twitter, DeviantArt, Yerf and Bluesky have no
    // up/down votes (Bluesky's heart is the like): show the score
    // without vote buttons.
    final String host = client.identity.host;
    // §938: Newgrounds detail shows the full star
    // rating (0 blam + halves to 5); the heart in
    // grid/detail/FAB is the 5-star vote.
    if (isNewgroundsHost(host)) {
      return NewgroundsStarRating(post: post);
    }
    final bool canVote =
        !isFurAffinityHost(host) &&
        !isTwitterHost(host) &&
        !isDeviantArtHost(host) &&
        !isYerfHost(host) &&
        !isYerfVclHost(host) &&
        !isBlueskyHost(host) &&
        !isPixivHost(host) &&
        !isRedditHost(host) &&
        !isAnthroArtHost(host) &&
        !isInkbunnyHost(host) &&
        !isRule34Host(host) &&
        !isWeasylHost(host) &&
        !isItakuHost(host) &&
        !isFursuitDbHost(host) &&
        !isReadOnlyCustomHostGalleryHost(host) &&
        !isWildDreamHost(host) &&
        !isBoothHost(host) &&
        !isItchHost(host) &&
        !isSoFurryHost(host) &&
        !isFListHost(host) &&
        // §814: Hanime images have no votes either.
        !isHanimeHost(host) &&
        !isPicartoHost(host) &&
        !isNewgroundsHost(host) &&
        !isTumblrHost(host) &&
        !isPawpalzHost(host) &&
        !isPawchiveHost(host);

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (!canVote)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text('${post.score}'),
              )
            else
              MutationBuilder(
                mutation: client.posts.useVote(id: post.id),
                builder: (context, state, mutate) {
                  final bool enabled = client.hasLogin && !state.isLoading;
                  return VoteDisplay(
                    vote: post.vote,
                    score: post.score,
                    onUpvote: enabled
                        ? (isLiked) async {
                            if ((await mutate((
                              upvote: true,
                              replace: !isLiked,
                            ))).isError) {
                              messenger.showSnackBar(
                                SnackBar(
                                  duration: const Duration(seconds: 1),
                                  content: Text(
                                    'Failed to upvote Post #${post.id}',
                                  ),
                                ),
                              );
                              return isLiked;
                            }
                            return !isLiked;
                          }
                        : null,
                    onDownvote: enabled
                        ? (isLiked) async {
                            if ((await mutate((
                              upvote: false,
                              replace: !isLiked,
                            ))).isError) {
                              messenger.showSnackBar(
                                SnackBar(
                                  duration: const Duration(seconds: 1),
                                  content: Text(
                                    'Failed to downvote Post #${post.id}',
                                  ),
                                ),
                              );
                              return isLiked;
                            }
                            return !isLiked;
                          }
                        : null,
                  );
                },
              ),
            if (supportsPostFavorite(host, headers: client.identity.headers))
              Row(
                children: [
                  Text(post.favCount.toString()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(
                      // §649: outline until liked, filled only
                      // when liked (like the bookmark).
                      _liked(context) ? Icons.favorite : Icons.favorite_border,
                      color: _liked(context)
                          ? Colors.pinkAccent
                          : IconTheme.of(context).color,
                    ),
                  ),
                ],
              ),
          ],
        ),
        const Divider(),
      ],
    );
  }
}

/// §879: heart inside a synthetic Streaming detail
/// (Bilibili/YouTube/TikTok/Hentai Haven video) —
/// same origin write and shared state as the list
/// card and playback bar hearts. A refused write
/// reverts and shows the origin error, never a
/// faked local like (§800).
class OriginLikeButton extends StatefulWidget {
  const OriginLikeButton({super.key});

  @override
  State<OriginLikeButton> createState() => _OriginLikeButtonState();
}

class _OriginLikeButtonState extends State<OriginLikeButton> {
  bool _busy = false;

  Future<void> _tap() async {
    if (_busy) return;
    final Future<void> Function(bool liked)? toggle =
        MultimediaDetailScope.onToggleOriginLikeOf(context);
    final ValueNotifier<bool>? liked = MultimediaDetailScope.originLikedOf(
      context,
    );
    if (toggle == null || liked == null) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final bool next = !liked.value;
    setState(() => _busy = true);
    try {
      await toggle(next);
      liked.value = next;
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ValueNotifier<bool>? liked = MultimediaDetailScope.originLikedOf(
      context,
    );
    if (liked == null ||
        MultimediaDetailScope.onToggleOriginLikeOf(context) == null) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<bool>(
      valueListenable: liked,
      builder: (context, isLiked, _) => IconButton(
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 46, minHeight: 48),
        iconSize: 27,
        icon: Icon(
          isLiked ? Icons.favorite : Icons.favorite_border,
          color: isLiked ? Colors.pinkAccent : IconTheme.of(context).color,
        ),
        tooltip: isLiked ? 'Remove from favourites' : 'Add to favourites',
        onPressed: _busy ? null : _tap,
      ),
    );
  }
}

class FavoriteButton extends StatelessWidget {
  const FavoriteButton({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    // §879: synthetic Streaming detail with an
    // account-synced origin like gets its heart.
    if (MultimediaDetailScope.isSynthetic(context) &&
        MultimediaDetailScope.onToggleOriginLikeOf(context) != null) {
      return const OriginLikeButton();
    }
    // §405 synthetic Multimedia post: no server favorite.
    if (MultimediaDetailScope.isSynthetic(context)) {
      return const SizedBox.shrink();
    }
    // §409 Creator: favourite only for a published link on
    // its own source.
    final CreatorDetailData? creator = CreatorDetailScope.of(context);
    if (creator != null && (!creator.publishedLink || !creator.clientMatches)) {
      return const SizedBox.shrink();
    }
    final client = context.watch<Client>();
    if (!supportsPostFavorite(
      client.identity.host,
      headers: client.identity.headers,
    )) {
      return const SizedBox.shrink();
    }
    // §638: Itaku's like is real but session-only; guests
    // get no heart (and no empty circle) anywhere.
    if (isItakuHost(client.identity.host) &&
        !hasItakuSession(client.identity.headers)) {
      return const SizedBox.shrink();
    }
    final settings = context.read<Settings>();
    final messenger = ScaffoldMessenger.of(context);

    final addMutation = client.posts.useAddFavorite();
    final removeMutation = client.posts.useRemoveFavorite();
    // §650: shared like state — a bar like fills this
    // heart (tile/detail) in real time, and vice versa.
    return ValueListenableBuilder<int>(
      valueListenable: PostFavoriteState.instance.version,
      builder: (context, _, _) {
        final bool liked =
            PostFavoriteState.instance.liked(
              host: client.identity.host,
              username: client.identity.username,
              postId: post.id,
            ) ??
            post.isFavorited;
        return MutationBuilder(
          mutation: liked ? removeMutation : addMutation,
          builder: (context, state, mutate) {
            return InkResponse(
              onTap: state.isLoading ? null : () {},
              child: AnimatedLikeButton(
                // §653: key by exact account + post. The
                // package keeps internal state and only
                // syncs when the prop changes, so switching
                // mode/source reused a filled heart for a
                // different post/account whose real state
                // was outline (and the tap then added a
                // favourite that failed). A new key starts
                // from the shared post+account state.
                key: ValueKey(
                  'favorite-${client.identity.host}|'
                  '${client.identity.username ?? ''}|${post.id}',
                ),
                isLiked: liked,
                // §1378: own button, no count padding shift (§1168);
                // size follows IconTheme (20 tile, 24 detail FAB).
                size: IconTheme.of(context).size ?? 24,
                likeBuilder: (isLiked) => Icon(
                  isLiked ? Icons.favorite : Icons.favorite_border,
                  size: IconTheme.of(context).size ?? 24,
                  color: isLiked
                      ? Colors.pinkAccent
                      : IconTheme.of(context).color,
                ),
                onTap: (_) async {
                  // §653: shared post+account state decides,
                  // never the button's internal animation state.
                  final bool isLiked = liked;
                  if (isNewgroundsHost(client.identity.host) ||
                      isPhilomenaHost(client.identity.host)) {
                    if (!postFavoriteSessionReady(client)) {
                      messenger.showSnackBar(
                        SnackBar(
                          duration: const Duration(seconds: 4),
                          content: Text(
                            context.tr(
                              isNewgroundsHost(client.identity.host)
                                  ? 'Sign in to Newgrounds (Edit account) and save the website session to vote 5 stars. Guest browsing keeps working; bookmarks stay local.'
                                  : 'Sign in on the website for this account (Edit account) and save the session with the checkmark to favorite posts.',
                            ),
                          ),
                        ),
                      );
                      return isLiked;
                    }
                    if (isLiked && isNewgroundsHost(client.identity.host)) {
                      // §938: no invented un-vote (Newgrounds only;
                      // Philomena unfave is a real toggle).
                      messenger.showSnackBar(
                        SnackBar(
                          duration: const Duration(seconds: 4),
                          content: Text(
                            context.tr(
                              'Your 5-star Newgrounds vote cannot be removed, only changed with the stars in the detail.',
                            ),
                          ),
                        ),
                      );
                      return isLiked;
                    }
                  }
                  if (isEhentaiFamilyHost(client.identity.host) &&
                      !hasCustomHostSession(client.identity.headers)) {
                    messenger.showSnackBar(
                      SnackBar(
                        duration: const Duration(seconds: 4),
                        content: Text(
                          'Sign in to ${ehentaiDisplayName(client.identity.host)} '
                          '(Edit account) and connect the website '
                          'session to favorite galleries. Guest '
                          'browsing keeps working.',
                        ),
                      ),
                    );
                    return isLiked;
                  }
                  if (isPawchiveHost(client.identity.host) &&
                      !hasPawchiveSession(client.identity.headers)) {
                    messenger.showSnackBar(
                      SnackBar(
                        duration: Duration(seconds: 3),
                        content: Text(
                          context.tr(
                            'Sign in to Pawchive (Edit account) and save the website session to favourite posts. Guest browsing keeps working.',
                          ),
                        ),
                      ),
                    );
                    return isLiked;
                  }
                  if (isWildDreamHost(client.identity.host) &&
                      !hasWildDreamSession(client.identity.headers)) {
                    messenger.showSnackBar(
                      SnackBar(
                        duration: Duration(seconds: 3),
                        content: Text(
                          context.tr(
                            'Sign in to WildDream (Edit account) and connect the website session to favorite posts. Guest browsing keeps working.',
                          ),
                        ),
                      ),
                    );
                    return isLiked;
                  }
                  if (isBlueskyHost(client.identity.host) &&
                      blueskySessionFromHeaders(client.identity.headers) ==
                          null) {
                    messenger.showSnackBar(
                      SnackBar(
                        duration: Duration(seconds: 3),
                        content: Text(
                          context.tr(
                            'Sign in to Bluesky (Edit account) to like posts.',
                          ),
                        ),
                      ),
                    );
                    return isLiked;
                  }
                  if (isSoFurryHost(client.identity.host) &&
                      !hasSoFurryWebsiteSession(client.identity.headers)) {
                    await maybeOpenSoFurryWebsiteSession(
                      context,
                      client.identity,
                    );
                    messenger.showSnackBar(
                      SnackBar(
                        duration: Duration(seconds: 4),
                        content: Text(
                          context.tr(
                            'SoFurry likes use your website session; sign in on the website and save manually with the checkmark, then like again.',
                          ),
                        ),
                      ),
                    );
                    return isLiked;
                  }
                  if (isTailspaceHost(client.identity.host) &&
                      !hasCustomHostSession(client.identity.headers)) {
                    await maybeOpenTailspaceWebsiteSession(
                      context,
                      client.identity,
                    );
                    messenger.showSnackBar(
                      SnackBar(
                        duration: Duration(seconds: 4),
                        content: Text(
                          context.tr(
                            'Tailspace favorites use your website session; sign in and save manually with the checkmark, then favorite again.',
                          ),
                        ),
                      ),
                    );
                    return isLiked;
                  }
                  // SoFurry/Tailspace with a saved website session
                  // fall through to the mutation, which only uses a
                  // form the site itself served and verifies the
                  // result — never a guest/read-only claim.
                  if (!isSoFurryHost(client.identity.host) &&
                      !isTailspaceHost(client.identity.host) &&
                      favoriteTapBlockedReadOnly(client.identity.host)) {
                    messenger.showSnackBar(
                      SnackBar(
                        duration: const Duration(seconds: 3),
                        content: Text(
                          isTailspaceHost(client.identity.host)
                              ? 'Tailspace favorites need an account; '
                                    'this guest source is read-only.'
                              : isFurPicHost(client.identity.host)
                              ? 'FurPic favorites need an account; '
                                    'this guest source is read-only.'
                              : isCustomHostGalleryHost(client.identity.host)
                              ? '${customHostDisplayName(client.identity.host)} '
                                    'is read-only in the app; favorites '
                                    'stay on the website.'
                              : isFursuitDbHost(client.identity.host)
                              ? 'db.fursuit.me has no favorites; this '
                                    'guest source is read-only.'
                              : isSoFurryHost(client.identity.host)
                              ? 'SoFurry likes are read-only in the app; '
                                    'like it on SoFurry instead.'
                              : 'anthro.art favorites need an account; '
                                    'this guest source is read-only.',
                        ),
                      ),
                    );
                    return isLiked;
                  }
                  // §653: Philomena faves write through the
                  // website session (the JSON API has no fave
                  // route) and Danbooru needs its login; with
                  // only an API key / guest identity the tap
                  // could only answer "Failed to add … to
                  // favorites". Say what is missing instead,
                  // on the exact account, and keep the heart
                  // at its real state.
                  if (!postFavoriteSessionReady(client) &&
                      (isPhilomenaHost(client.identity.host) ||
                          !client.hasLogin)) {
                    messenger.showSnackBar(
                      SnackBar(
                        duration: const Duration(seconds: 4),
                        content: Text(
                          isPhilomenaHost(client.identity.host)
                              ? 'Sign in on the website for this '
                                    'account (Edit account) and save '
                                    'the session with the checkmark '
                                    'to favorite posts.'
                              : 'Sign in to this account '
                                    '(Edit account) to favorite posts.',
                        ),
                      ),
                    );
                    return isLiked;
                  }
                  final result = await mutate(post.id);
                  if (result.isError) {
                    // Surface the specific failure (session expired,
                    // browser check, unparseable page) when the
                    // mutation carries one, instead of only the
                    // generic toast.
                    final Object? error = result.error;
                    final String detail =
                        !(isFurAffinityHost(client.identity.host) ||
                            isDeviantArtHost(client.identity.host) ||
                            isSoFurryHost(client.identity.host) ||
                            isTailspaceHost(client.identity.host) ||
                            isFListHost(client.identity.host) ||
                            isWildDreamHost(client.identity.host) ||
                            isEhentaiFamilyHost(client.identity.host) ||
                            isBoothHost(client.identity.host) ||
                            isPixivHost(client.identity.host) ||
                            isInkbunnyHost(client.identity.host) ||
                            isItakuHost(client.identity.host) ||
                            isNewgroundsHost(client.identity.host) ||
                            // §1224: Philomena detail (expired
                            // session / status) was swallowed
                            // by the generic toast on Furbooru.
                            isPhilomenaHost(client.identity.host))
                        ? ''
                        : switch (error) {
                            UnsupportedError(:final message) =>
                              message?.toString() ?? '',
                            DeviantArtException(:final message) => message,
                            BoothException(:final message) => message,
                            PixivException(:final message) => message,
                            InkbunnyException(:final message) => message,
                            ItakuException(:final message) => message,
                            WildDreamException(:final message) => message,
                            ItchException(:final message) => message,
                            EhentaiException(:final message) => message,
                            FormatException(:final message) => message,
                            DioException(:final message) => message ?? '',
                            _ => '',
                          };
                    messenger.showSnackBar(
                      SnackBar(
                        duration: const Duration(seconds: 5),
                        content: Text(
                          detail.isEmpty
                              ? isLiked
                                    ? 'Failed to remove Post #${post.id} '
                                          'from favorites'
                                    : 'Failed to add Post #${post.id} '
                                          'to favorites'
                              : detail,
                        ),
                      ),
                    );
                    return isLiked;
                  }
                  if (!isLiked &&
                      settings.upvoteFavs.value &&
                      !isBlueskyHost(client.identity.host) &&
                      !isPixivHost(client.identity.host) &&
                      !isRedditHost(client.identity.host) &&
                      !isAnthroArtHost(client.identity.host) &&
                      !isInkbunnyHost(client.identity.host) &&
                      !isRule34Host(client.identity.host) &&
                      !isFursuitDbHost(client.identity.host) &&
                      !isReadOnlyCustomHostGalleryHost(client.identity.host) &&
                      !isWildDreamHost(client.identity.host) &&
                      !isEhentaiFamilyHost(client.identity.host) &&
                      !isBoothHost(client.identity.host) &&
                      !isItchHost(client.identity.host) &&
                      !isFListHost(client.identity.host) &&
                      !isSoFurryHost(client.identity.host) &&
                      !isNewgroundsHost(client.identity.host)) {
                    // upvote is best-effort once the favorite succeeded
                    await client.posts.useVote(id: post.id).mutate((
                      upvote: true,
                      replace: true,
                    ));
                  }
                  return !isLiked;
                },
              ),
            );
          },
        );
      },
    );
  }
}

/// §323: local bookmark toggle — the local alternative to the
/// source's like. Works for guests and read-only sources too;
/// never writes to the source account. [host] defaults to the
/// active source; foreign-host surfaces pass the post's host.
class LocalBookmarkButton extends StatelessWidget {
  const LocalBookmarkButton({
    super.key,
    required this.post,
    this.host,
    this.compact = false,
    this.size,
  });

  final Post post;
  final String? host;
  final bool compact;

  /// §625: explicit touch target/icon size (playback bar).
  final double? size;

  @override
  Widget build(BuildContext context) {
    final String effectiveHost =
        host ??
        MultimediaDetailScope.originHostOf(context) ??
        context.read<Client>().identity.host;
    return ValueListenableBuilder<int>(
      valueListenable: LocalPostBookmarks.instance.version,
      builder: (context, _, _) {
        final bool bookmarked = LocalPostBookmarks.instance.isBookmarked(
          host: effectiveHost,
          postId: post.id,
        );
        return IconButton(
          visualDensity: compact ? VisualDensity.compact : null,
          padding: compact ? EdgeInsets.zero : null,
          constraints: size != null
              ? BoxConstraints(minWidth: size! + 16, minHeight: size! + 16)
              : compact
              ? const BoxConstraints(minWidth: 28, minHeight: 28)
              : null,
          iconSize: size ?? (compact ? 18 : null),
          icon: Icon(
            bookmarked ? Icons.bookmark : Icons.bookmark_border,
            color: bookmarked ? Theme.of(context).colorScheme.primary : null,
          ),
          tooltip: bookmarked
              ? 'Remove local bookmark'
              : 'Bookmark locally (only in FluffyHoofs)',
          onPressed: () async {
            final bool added = await LocalPostBookmarks.instance.toggle(
              post: post,
              host: effectiveHost,
              url: postPageUrl(post: post, host: effectiveHost),
            );
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  duration: const Duration(seconds: 2),
                  content: Text(
                    added ? 'Bookmarked locally' : 'Bookmark removed',
                  ),
                ),
              );
            }
          },
        );
      },
    );
  }
}

/// §938: Newgrounds star rating in the detail — 0
/// (blam) plus half stars to 5, the site's own scale.
/// The heart elsewhere is the 5-star vote; a filled
/// heart means the current vote is 5, any other vote
/// shows here honestly and the heart stays outline.
/// Guest taps get the sign-in hint, never a local vote.
class NewgroundsStarRating extends StatefulWidget {
  const NewgroundsStarRating({super.key, required this.post});

  final Post post;

  @override
  State<NewgroundsStarRating> createState() => _NewgroundsStarRatingState();
}

class _NewgroundsStarRatingState extends State<NewgroundsStarRating> {
  double? _current;
  bool _busy = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final Client client = context.read<Client>();
    if (!postFavoriteSessionReady(client)) {
      if (mounted) setState(() => _loaded = true);
      return;
    }
    final double? current = await client.posts.newgroundsCurrentVote(
      widget.post,
    );
    if (!mounted) return;
    setState(() {
      _current = current;
      _loaded = true;
    });
  }

  Future<void> _vote(double stars) async {
    if (_busy) return;
    final Client client = context.read<Client>();
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    if (!postFavoriteSessionReady(client)) {
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 4),
          content: Text(
            context.tr(
              'Sign in to Newgrounds (Edit account) and save the website session to vote. Guest browsing keeps working; bookmarks stay local.',
            ),
          ),
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await client.posts.newgroundsVote(widget.post, stars);
      if (!mounted) return;
      setState(() => _current = stars);
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            '${context.tr('Voted')} $stars ${context.tr('stars on Newgrounds')}',
          ),
        ),
      );
    } on Object catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text(e is UnsupportedError ? '${e.message}' : '$e'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final double current = _current ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: context.tr('Vote 0 stars (blam)'),
              icon: Icon(
                Icons.block,
                color: _current == 0
                    ? Theme.of(context).colorScheme.error
                    : IconTheme.of(context).color,
              ),
              onPressed: _busy ? null : () => _vote(0),
            ),
            for (int star = 1; star <= 5; star++)
              SizedBox(
                width: 36,
                height: 40,
                child: Stack(
                  children: [
                    Center(
                      child: Icon(
                        current >= star
                            ? Icons.star
                            : current >= star - 0.5
                            ? Icons.star_half
                            : Icons.star_border,
                        color: current >= star - 0.5
                            ? Colors.amber
                            : IconTheme.of(context).color,
                        size: 30,
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: _busy ? null : () => _vote(star - 0.5),
                          ),
                        ),
                        Expanded(
                          child: InkWell(
                            onTap: _busy ? null : () => _vote(star.toDouble()),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            const SizedBox(width: 8),
            if (_busy || !_loaded)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Text(
                _current == null
                    ? context.tr('Vote on Newgrounds')
                    : '${context.tr('Your vote')}: $_current/5',
              ),
          ],
        ),
        const Divider(),
      ],
    );
  }
}
