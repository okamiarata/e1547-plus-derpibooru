import 'package:e1547/post/data/post.dart';
import 'package:e1547/shared/data/anthroart.dart';
import 'package:e1547/shared/data/bluesky.dart';
import 'package:e1547/shared/data/booth.dart';
import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:e1547/shared/data/danbooru.dart';
import 'package:e1547/shared/data/deviantart.dart';
import 'package:e1547/shared/data/ehentai.dart';
import 'package:e1547/shared/data/furpic.dart';
import 'package:e1547/shared/data/fursuitdb.dart';
import 'package:e1547/shared/data/inkbunny.dart';
import 'package:e1547/shared/data/itaku.dart';
import 'package:e1547/shared/data/komga.dart';
import 'package:e1547/shared/data/mangadex.dart';
import 'package:e1547/shared/data/hosts.dart';
import 'package:e1547/shared/data/rule34.dart';
import 'package:e1547/shared/data/pixiv.dart';
import 'package:e1547/shared/data/reddit.dart';
import 'package:e1547/shared/data/sofurry.dart';
import 'package:e1547/shared/data/tailspace.dart';
import 'package:e1547/shared/data/twitter.dart';
import 'package:e1547/shared/data/weasyl.dart';
import 'package:e1547/shared/data/wilddream.dart';
import 'package:e1547/shared/data/yerf.dart';

/// Hosts whose posts live under `/images/<id>`.
const Set<String> _philomenaHosts = {
  'derpibooru.org',
  'furbooru.org',
  'ponybooru.org',
  'tantabus.ai',
};

/// Hosts whose posts live under `/posts/<id>`.
const Set<String> _e621Hosts = {'e621.net', 'e926.net', 'blep.art'};

String _bareHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  for (final String prefix in const ['www.', 'old.', 'm.', 'np.', 'sh.']) {
    if (name.startsWith(prefix)) {
      name = name.substring(prefix.length);
      break;
    }
  }
  return name;
}

/// The search tag that lists [username]'s own uploads on [host]:
/// Danbooru-family hosts (`e621.net`, `e926.net`, `blep.art`)
/// search by `user:<username>`; every other host — Philomena
/// keeps `uploader:` (verified live: 11 posts on Derpibooru) and
/// FurAffinity keeps it too (its adapter translates it to
/// `@username`).
String uploaderSearchTag(String host, String username) =>
    // §720: MangaDex/ToonKotsu authors search as
    // artist:<name_with_underscores> (spaces would split
    // the token and the name became a title search).
    isMangaDexHost(host) || isToonkotsuHost(host)
    ? 'artist:${username.trim().replaceAll(' ', '_')}'
    : isDanbooruUploadHost(host) ||
          isBlueskyHost(host) ||
          isPixivHost(host) ||
          isRedditHost(host) ||
          isAnthroArtHost(host) ||
          isFursuitDbHost(host) ||
          isTailspaceHost(host) ||
          isFurPicHost(host) ||
          isCustomHostGalleryHost(host) ||
          isWildDreamHost(host) ||
          isBoothHost(host) ||
          isWeasylHost(host) ||
          isSoFurryHost(host) ||
          isDeviantArtHost(host) ||
          isTwitterHost(host) ||
          isFListHost(host) ||
          isYerfHost(host)
    ? 'user:$username'
    : 'uploader:$username';

/// A parsed published-post URL: its bare host, post id and
/// canonical URL, or `null` when [url] is not a post on a
/// supported source.
///
/// Recognised shapes (trailing path segments after the id, such
/// as a slug, are accepted; query and fragment are ignored):
/// Philomena hosts (`derpibooru.org`, `furbooru.org`,
/// `ponybooru.org`, `tantabus.ai`) with `/images/<id>`; e621
/// family (`e621.net`, `e926.net`, `blep.art`) with `/posts/<id>`;
/// FurAffinity with `/view/<id>`; Bluesky with
/// `/profile/<handle>/post/<rkey>` (the post id is the provisional
/// handle+rkey hash, and the ref is registered so the detail
/// fetch can resolve it).
({String host, int? postId, String url})? parsePublishedPostUrl(String url) {
  final BlueskyLink? bluesky = parseBlueskyLink(url);
  if (bluesky != null &&
      bluesky.kind == 'post' &&
      bluesky.handle != null &&
      bluesky.rkey != null) {
    final int postId = registerBlueskyPostRef(
      BlueskyPostRef(handle: bluesky.handle, rkey: bluesky.rkey),
    );
    return (
      host: 'bsky.app',
      postId: postId,
      url: blueskyPostUrl(bluesky.handle!, bluesky.rkey!),
    );
  }
  final PixivLink? pixiv = parsePixivLink(url);
  if (pixiv != null && (pixiv.kind == 'artwork' || pixiv.kind == 'novel')) {
    return (
      host: 'pixiv.net',
      postId: pixiv.kind == 'novel' ? pixivNovelPostId(pixiv.id) : pixiv.id,
      url: pixiv.url,
    );
  }
  final RedditLink? reddit = parseRedditLink(url);
  if (reddit != null && reddit.kind == 'post') {
    return (host: 'reddit.com', postId: reddit.numericPostId, url: reddit.url);
  }
  final AnthroArtLink? anthroArt = parseAnthroArtLink(url);
  if (anthroArt != null && anthroArt.kind == 'post') {
    return (host: 'anthro.art', postId: anthroArt.postId, url: anthroArt.url);
  }
  final Rule34Link? rule34 = parseRule34Link(url);
  if (rule34 != null && rule34.kind == 'post') {
    return (
      host: 'rule34.xxx',
      postId: rule34.postId,
      url: rule34PostUrl(rule34.postId!),
    );
  }
  final InkbunnyLink? inkbunny = parseInkbunnyLink(url);
  if (inkbunny != null && inkbunny.kind == 'post') {
    return (
      host: 'inkbunny.net',
      postId: inkbunny.postId,
      url: inkbunnyPostUrl(inkbunny.postId!),
    );
  }
  final WeasylLink? weasyl = parseWeasylLink(url);
  if (weasyl != null && weasyl.kind == 'post') {
    return (
      host: 'weasyl.com',
      postId: weasyl.postId,
      url: weasylPostUrl(weasyl.postId!),
    );
  }
  final FursuitDbLink? fursuitDb = parseFursuitDbLink(url);
  if (fursuitDb != null && fursuitDb.kind == 'suit') {
    return (
      host: 'db.fursuit.me',
      postId: fursuitDb.suitId,
      url: fursuitDb.url,
    );
  }
  final WildDreamLink? wildDream = parseWildDreamLink(url);
  if (wildDream != null && wildDream.kind == 'post') {
    return (
      host: 'wilddream.net',
      postId: wildDream.postId,
      url: wildDream.url,
    );
  }
  final SoFurryLink? soFurry = parseSoFurryLink(url);
  if (soFurry != null && soFurry.kind == 'post') {
    return (
      host: 'sofurry.com',
      postId: registerSoFurryPostRef(
        SoFurryPostRef(submissionId: soFurry.submissionId!),
      ),
      url: soFurry.url,
    );
  }
  final TailspaceLink? tailspace = parseTailspaceLink(url);
  if (tailspace != null && tailspace.kind == 'comic') {
    return (
      host: 'tailspace.com',
      postId: registerTailspaceComicLink(url),
      url: tailspace.url,
    );
  }
  if (tailspace != null &&
      tailspace.kind == 'post' &&
      tailspace.postId != null) {
    final int synthetic = tailspacePostSyntheticId(tailspace.postId!);
    registerTailspacePostUrl(synthetic, tailspace.url);
    return (host: 'tailspace.com', postId: synthetic, url: tailspace.url);
  }
  final FurPicLink? furPic = parseFurPicLink(url);
  if (furPic != null) {
    registerFurPicPicture(furPic.snowflake);
    return (host: 'furpic.net', postId: furPic.postId, url: furPic.url);
  }
  final CustomHostLink? customHost = parseCustomHostLink(url);
  if (customHost != null && customHost.kind == 'post') {
    return (
      host: customHost.source.host,
      postId: customHost.postId,
      url: customHost.url,
    );
  }
  final YerfLink? yerf = parseYerfLink(url);
  if (yerf != null && yerf.kind == 'work') {
    return (
      host: 'yerf.metafur.org',
      postId: registerYerfWorkRef(yerf.slug!, yerf.file!),
      url: yerfGalleryUrl(yerf.slug!),
    );
  }
  final DeviantArtLink? deviantArt = parseDeviantArtLink(url);
  if (deviantArt != null &&
      deviantArt.kind == 'deviation' &&
      deviantArt.deviationId != null) {
    registerDeviantArtCanonicalUrl(deviantArt.deviationId!, url);
    return (
      host: 'deviantart.com',
      postId: deviantArt.deviationId,
      url: deviantArtCanonicalUrl(deviantArt.deviationId!)!,
    );
  }
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  final String host = _bareHost(uri.host);
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length < 2) return null;
  final int? postId = int.tryParse(segments[1]);
  if (postId == null) return null;
  if (_philomenaHosts.contains(host) && segments[0] == 'images') {
    return (host: host, postId: postId, url: 'https://$host/images/$postId');
  }
  if (_e621Hosts.contains(host) && segments[0] == 'posts') {
    return (host: host, postId: postId, url: 'https://$host/posts/$postId');
  }
  if (host == 'furaffinity.net' && segments[0] == 'view') {
    return (host: host, postId: postId, url: 'https://www.$host/view/$postId');
  }
  return null;
}

/// The video id of a YouTube link (`watch?v=…`, `youtu.be/<id>`,
/// `shorts/<id>`, `embed/<id>` incl. youtube-nocookie), or
/// `null` when [url] is not a YouTube link.
String? youTubeVideoId(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (host == 'youtu.be') {
    return segments.isNotEmpty ? segments.first : null;
  }
  if (host == 'youtube.com' ||
      host == 'www.youtube.com' ||
      host == 'm.youtube.com' ||
      host == 'music.youtube.com' ||
      host == 'youtube-nocookie.com' ||
      host == 'www.youtube-nocookie.com') {
    if (segments.isNotEmpty &&
        const {'shorts', 'embed', 'live', 'v'}.contains(segments[0])) {
      return segments.length >= 2 ? segments[1] : null;
    }
    final String? videoId = uri.queryParameters['v'];
    return uri.path == '/watch' && videoId != null && videoId.isNotEmpty
        ? videoId
        : null;
  }
  return null;
}

/// Whether [url] is a direct image link: an http(s) URL whose
/// path ends in an image extension. Such a URL renders as an image
/// as-is (no fetch needed); anything else that is not a
/// publication link cannot.
bool isDirectImageUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return false;
  }
  final String path = uri.path.toLowerCase();
  final int dot = path.lastIndexOf('.');
  if (dot < 0) return false;
  return const {
    'png',
    'jpg',
    'jpeg',
    'gif',
    'webp',
    'bmp',
  }.contains(path.substring(dot + 1));
}

/// Whether [url] is a YouTube video link: `youtube.com/watch?v=…`
/// (including `music.youtube.com`), `youtu.be/<id>`,
/// `youtube.com/shorts/<id>` or an `embed/<id>` URL — in each
/// case a video id must be present.
bool isYouTubeUrl(String url) => youTubeVideoId(url) != null;

/// The canonical post URL for a post id on [host]: the same
/// per-host path shapes as [parsePublishedPostUrl]. An unknown
/// host gets `https://<host>/` — this never throws.
String manualPublishedUrl({required String host, required int postId}) {
  final String bare = _bareHost(host);
  if (bare.isEmpty) return '';
  if (_philomenaHosts.contains(bare)) {
    return 'https://$bare/images/$postId';
  }
  if (_e621Hosts.contains(bare)) {
    return 'https://$bare/posts/$postId';
  }
  if (bare == 'furaffinity.net') {
    return 'https://www.$bare/view/$postId';
  }
  if (bare == 'deviantart.com') {
    return deviantArtCanonicalUrl(postId) ?? 'https://www.deviantart.com/';
  }
  if (bare == 'pixiv.net') {
    final int? novelId = pixivDecodeNovelPostId(postId);
    if (novelId != null) return pixivNovelUrl(novelId);
    final int illustId = pixivDecodePagePostId(postId)?.illustId ?? postId;
    return pixivArtworkUrl(illustId);
  }
  if (bare == 'reddit.com') {
    final int parentId =
        redditDecodeGalleryPagePostId(postId)?.parentId ?? postId;
    return redditPostUrl(redditBase36Id(parentId));
  }
  if (bare == 'anthro.art') {
    return anthroArtPostUrl(postId);
  }
  if (bare == 'rule34.xxx') {
    return rule34PostUrl(postId);
  }
  if (bare == 'inkbunny.net') {
    return inkbunnyPostUrl(
      inkbunnyDecodePagePostId(postId)?.submissionId ?? postId,
    );
  }
  if (bare == 'weasyl.com') {
    return weasylPostUrl(postId);
  }
  if (bare == 'e-hentai.org' || bare == 'exhentai.org') {
    // §258: the exact gallery, never the homepage. The
    // token is part of the URL and only ever comes from a
    // gallery seen this run (registry) — never invented.
    final int gid = ehentaiDecodePagePostId(postId)?.gid ?? postId;
    final EhentaiGalleryRef? ref = ehentaiGalleryRef(bare, gid);
    return ref?.url ?? ehentaiBaseUrl(bare);
  }
  if (bare == 'itaku.ee') {
    return postId < 0 ? itakuPostUrl(-postId) : itakuImageUrl(postId);
  }
  if (bare == 'sofurry.com') {
    final SoFurryPostRef? ref = soFurryPostRefForId(postId);
    return ref == null ? soFurryBaseUrl : soFurryPostUrl(ref.submissionId);
  }
  if (bare == 'wilddream.net' || bare == 'static.zjuapa.com') {
    return wildDreamPostUrl(postId);
  }
  if (bare == 'yerf.metafur.org') {
    // Yerf ids are hashes with no URL in them; a work seen this
    // run resolves to its artist gallery page.
    final ref = yerfWorkRef(postId);
    return ref == null ? yerfBaseUrl : yerfGalleryUrl(ref.slug);
  }
  if (bare == 'db.fursuit.me') {
    final int suitId = fursuitDbDecodeChildPostId(postId)?.suitId ?? postId;
    return fursuitDbSuitUrl(suitId);
  }
  if (bare == 'furpic.net') {
    final String? snowflake = furPicSnowflakeForId(postId);
    return snowflake == null
        ? 'https://furpic.net/drawings'
        : furPicPictureUrl(snowflake);
  }
  if (bare == 'tailspace.com') {
    // Regular posts carry a synthetic id and their exact
    // artist/post URL is registered when seen. Comic URLs
    // carry the title, not the id, so those likewise resolve
    // from the registry; /browse is only the last resort for
    // an id never seen this run.
    final String? postUrl = tailspacePostUrlForId(postId);
    if (postUrl != null) return postUrl;
    final int comicId = tailspaceDecodeChildPostId(postId)?.comicId ?? postId;
    return tailspaceComicUrlForId(comicId) ??
        tailspaceComicUrlForId(postId) ??
        'https://tailspace.com/browse';
  }
  final CustomHostSource? customHost = customHostGallerySourceForHost(bare);
  if (customHost != null) {
    return customHostPostUrlForId(postId) ?? customHostBrowseUrl(customHost);
  }
  if (bare == 'bsky.app') {
    // A Bluesky id carries no handle/rkey; only a ref seen this
    // run can rebuild the canonical URL.
    return blueskyPostRefForId(postId)?.webUrl ?? 'https://bsky.app/';
  }
  return 'https://$bare/';
}

/// The canonical page URL of [post] on [host] (the active source's
/// identity host — a full URL or a bare hostname): the same
/// per-host path shapes as [manualPublishedUrl], so a saved URL
/// round-trips through [parsePublishedPostUrl] and the References
/// grid. The share action's `withHost(post.link)` (`/posts/<id>`
/// on every host) does not round-trip — e.g.
/// `derpibooru.org/posts/<id>` is not a Derpibooru post link —
/// so it is not used here. Twitter is the exception: its
/// canonical URL is the x.com status URL the post carries in
/// [Post.sources] (`https://x.com/i/status/<id>` when the sources
/// hold no status link for this post).
String postPageUrl({required Post post, required String host}) {
  // §434 synthetic Multimedia posts (radio/local/streaming)
  // carry negative ids: never build a page URL from the
  // active host (FA view/-7); the real URL is in sources,
  // else the playable file URL.
  if (post.id < 0) {
    for (final String source in post.sources) {
      if (source.startsWith('http://') || source.startsWith('https://')) {
        return source;
      }
    }
    final String? file = post.file;
    if (file != null &&
        (file.startsWith('http://') || file.startsWith('https://'))) {
      return file;
    }
    return '';
  }
  if (isDeviantArtHost(host)) {
    // Browse/Copy URL must be the exact deviation, never the
    // site root: sources carry the canonical slug URL, the
    // registry preserves it for id-only surfaces, and the
    // author+id route is the last exact fallback.
    for (final String source in post.sources) {
      final DeviantArtLink? link = parseDeviantArtLink(source);
      if (link?.kind == 'deviation' && link?.deviationId == post.id) {
        registerDeviantArtCanonicalUrl(post.id, source);
        return deviantArtCanonicalUrl(post.id)!;
      }
    }
    final String? registered = deviantArtCanonicalUrl(post.id);
    if (registered != null) return registered;
    final String? author = post.uploaderName?.trim();
    if (author != null && author.isNotEmpty) {
      return deviantArtDeviationUrl(author, post.id);
    }
    return 'https://www.deviantart.com/';
  }
  if (isYerfHost(host)) {
    // Copy URL/Browse go to the artist page: Yerf works have no
    // post page of their own, only the gallery and the file.
    for (final String source in post.sources) {
      final YerfLink? link = parseYerfLink(source);
      if (link?.slug != null) return yerfGalleryUrl(link!.slug!);
    }
    final ref = yerfWorkRef(post.id);
    if (ref != null) return yerfGalleryUrl(ref.slug);
    if (post.file != null) {
      final YerfLink? link = parseYerfLink(post.file!);
      if (link?.slug != null) return yerfGalleryUrl(link!.slug!);
    }
    return yerfBaseUrl;
  }
  if (isRedditHost(host)) {
    for (final String source in post.sources) {
      final RedditLink? link = parseRedditLink(source);
      if (link != null && link.kind == 'post') return source;
    }
    return manualPublishedUrl(host: host, postId: post.id);
  }
  if (isBlueskyHost(host)) {
    for (final String source in post.sources) {
      final BlueskyLink? link = parseBlueskyLink(source);
      if (link != null && link.kind == 'post') return source;
    }
    return manualPublishedUrl(host: host, postId: post.id);
  }
  if (isTailspaceHost(host)) {
    // Browse/Copy URL must be the exact post/comic/page.
    // Regular posts were ignored here because only comic
    // sources were accepted, so they fell through to /browse
    // despite carrying /artist/<name>/post/<id> in sources.
    for (final String source in post.sources) {
      final TailspaceLink? link = parseTailspaceLink(source);
      if (link == null) continue;
      if (link.kind == 'post' &&
          tailspacePostSyntheticId(link.postId!) == post.id) {
        registerTailspacePostUrl(post.id, link.url);
        return link.url;
      }
      if (link.kind == 'comic' && !isTailspacePostId(post.id)) {
        // Preserve a served #page-<hash> fragment for a page
        // child; link.url would strip it back to the pool.
        return source.trim();
      }
    }
    final String? registeredPost = tailspacePostUrlForId(post.id);
    if (registeredPost != null) return registeredPost;
    final String? artist = post.uploaderName?.trim();
    if (isTailspacePostId(post.id) && artist != null && artist.isNotEmpty) {
      return tailspacePostUrl(artist, post.id - tailspacePostIdOffset);
    }
    return manualPublishedUrl(host: host, postId: post.id);
  }
  if (isFurPicHost(host)) {
    for (final String source in post.sources) {
      if (parseFurPicLink(source) != null) return source;
    }
    return manualPublishedUrl(host: host, postId: post.id);
  }
  if (isCustomHostGalleryHost(host)) {
    for (final String source in post.sources) {
      final CustomHostLink? link = parseCustomHostLink(source);
      if (link != null && link.kind == 'post') return source;
    }
    return manualPublishedUrl(host: host, postId: post.id);
  }
  if (isSoFurryHost(host)) {
    for (final String source in post.sources) {
      final SoFurryLink? link = parseSoFurryLink(source);
      if (link != null && link.kind == 'post') return link.url;
    }
    final SoFurryPostRef? ref = soFurryPostRefForId(post.id);
    if (ref != null) return soFurryPostUrl(ref.submissionId);
    return soFurryBaseUrl;
  }
  if (isFListHost(host)) {
    // Browse/Copy URL/Share go to the character profile:
    // an F-List image has no page of its own, it lives on
    // /c/<name>/ (the site opens the profile from an image).
    // Without this branch it fell through to the site root
    // (phone 2026-12-11), ignoring the exact profile every
    // F-List post already carries in sources.
    for (final String source in post.sources) {
      final Uri? uri = Uri.tryParse(source.trim());
      if (uri == null || !isFListHost(uri.host)) continue;
      final List<String> segments = uri.pathSegments
          .where((segment) => segment.isNotEmpty)
          .toList();
      if (segments.length == 2 && segments[0] == 'c') {
        return 'https://www.f-list.net/c/'
            '${Uri.encodeComponent(segments[1])}/';
      }
    }
    final String? name = post.uploaderName?.trim();
    if (name != null && name.isNotEmpty) {
      return 'https://www.f-list.net/c/${Uri.encodeComponent(name)}/';
    }
    final List<String>? artist = post.tags['artist'];
    if (artist != null && artist.isNotEmpty && artist.first.isNotEmpty) {
      final String tagName = artist.first.replaceAll('_', ' ').trim();
      if (tagName.isNotEmpty) {
        return 'https://www.f-list.net/c/${Uri.encodeComponent(tagName)}/';
      }
    }
    return 'https://www.f-list.net/';
  }
  if (isEhentaiFamilyHost(host)) {
    for (final String source in post.sources) {
      final EhentaiLink? link = parseEhentaiLink(source);
      if (link != null && link.kind == 'gallery') return source.trim();
    }
    return manualPublishedUrl(host: host, postId: post.id);
  }
  // §289 Komga: the book URL on the user's own server.
  registerKomgaBase(host);
  for (final String source in post.sources) {
    if (parseKomgaLink(source) != null) return source.trim();
  }
  if (isItakuHost(host)) {
    for (final String source in post.sources) {
      if (parseItakuLink(source) != null) return source.trim();
    }
    return manualPublishedUrl(host: host, postId: post.id);
  }
  if (isWildDreamHost(host)) {
    return wildDreamPostUrl(post.id);
  }
  if (isBoothHost(host)) {
    return boothItemUrl(post.id);
  }
  if (isTwitterHost(host)) {
    for (final String source in post.sources) {
      final TwitterLink? link = parseTwitterLink(source);
      if (link != null && link.kind == 'status' && link.statusId == post.id) {
        return source;
      }
    }
    return 'https://x.com/i/status/${post.id}';
  }
  final String manual = manualPublishedUrl(host: host, postId: post.id);
  // §1027 (Okami 2026-12-25 20:06 CST): Newgrounds Copy
  // URL/Browse copied the site root while Sources held the
  // exact art/view page — its synthetic id cannot rebuild
  // the slug URL, and no branch read sources. Sweep: when
  // the id-built URL is only the host root, a same-host
  // non-root source the post already carries is its page
  // (Newgrounds art/portal/audio, itch.io, Tumblr and any
  // sister whose slug lives only in sources). An external
  // original-source link never wins: host must match.
  final Uri? manualUri = Uri.tryParse(manual);
  if (manualUri != null &&
      manualUri.pathSegments.where((s) => s.isNotEmpty).isEmpty) {
    final String bare = _bareHost(host);
    for (final String source in post.sources) {
      final Uri? uri = Uri.tryParse(source.trim());
      if (uri == null ||
          (uri.scheme != 'http' && uri.scheme != 'https') ||
          (_bareHost(uri.host) != bare &&
              !_bareHost(uri.host).endsWith('.$bare')) ||
          uri.pathSegments.where((s) => s.isNotEmpty).isEmpty) {
        continue;
      }
      return source.trim();
    }
  }
  return manual;
}

/// Canonical URL for a stored local post [path] (history entries
/// keep the generic `/posts/<id>` shape) on [host]: FurAffinity
/// posts live under `/view/<id>` and Philomena posts under
/// `/images/<id>`, so sharing the stored path verbatim 404s there.
/// Non-post paths are hosted unchanged.
/// §237: the link a downloaded post opens. Rows recorded
/// before the fix stored `https://https://<host>/posts/<id>`
/// (the identity host already carries its scheme, and
/// `/posts/` is only Danbooru's shape), so opening one fell
/// into the article reader's "Could not load this article".
/// Repair those rows on open: drop the doubled scheme and
/// canonicalize the path for the source host (Philomena
/// `/images/<id>`, FurAffinity `/view/<id>/`).
String repairedDownloadPostLink({
  required String postUrl,
  required String source,
  required Object? postId,
}) {
  String link = postUrl.trim();
  while (link.startsWith('https://https://') ||
      link.startsWith('https://http://') ||
      link.startsWith('http://https://') ||
      link.startsWith('http://http://')) {
    link = link.substring(link.indexOf('://') + 3);
  }
  final Uri? uri = Uri.tryParse(link);
  if (uri != null && uri.host.isNotEmpty && uri.path.isNotEmpty) {
    return canonicalHostedPostUrl(host: uri.host, path: uri.path);
  }
  final int? id = postId is int ? postId : int.tryParse('$postId');
  if (source.trim().isNotEmpty && id != null) {
    return canonicalHostedPostUrl(host: source, path: '/posts/$id');
  }
  return link;
}

String canonicalHostedPostUrl({required String host, required String path}) {
  final Uri? uri = Uri.tryParse(path);
  final List<String> segments =
      uri?.pathSegments.where((segment) => segment.isNotEmpty).toList() ??
      const [];
  if (segments.length == 2 &&
      (segments[0] == 'posts' ||
          segments[0] == 'images' ||
          segments[0] == 'view' ||
          segments[0] == 'p')) {
    final int? postId = int.tryParse(segments[1]);
    if (postId != null) {
      final String url = manualPublishedUrl(host: host, postId: postId);
      if (url.isNotEmpty && !url.endsWith('/')) return url;
    }
  }
  final String bare = _bareHost(host);
  if (bare.isEmpty) return path;
  return path.startsWith('/') ? 'https://$bare$path' : 'https://$bare/$path';
}
