import 'package:e1547/post/post.dart';

/// §660 Newgrounds guest Gallery: the site's own public
/// RSS feeds are guest-readable (already used in Feeds);
/// the preset had no Gallery client, so the generic
/// Danbooru client asked www.newgrounds.com/posts.json
/// and the bot wall answered HTTP 403. Home reads the
/// latest-submissions feed; page 2+ has no RSS equivalent
/// and ends honestly instead of repeating page 1.
const String newgroundsLatestRss =
    'https://www.newgrounds.com/feeds/latestsubmissions.rss';

/// §765: titles arrived with raw entities
/// (&quot;, &lt;3) — decode all of them, numeric too.
String newgroundsDecodeEntities(String value) {
  String out = value
      .replaceAll('&quot;', '"')
      .replaceAll('&#34;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ');
  out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
    final int? code = int.tryParse(m.group(1) ?? '');
    return code == null ? m.group(0)! : String.fromCharCode(code);
  });
  return out.replaceAll('&amp;', '&');
}

String _text(String xml, String tag) {
  final RegExpMatch? m = RegExp(
    '<$tag>(?:<!\\[CDATA\\[)?(.*?)(?:\\]\\]>)?</$tag>',
    dotAll: true,
  ).firstMatch(xml);
  return newgroundsDecodeEntities(m?.group(1) ?? '').trim();
}

List<Post> newgroundsPostsFromRss(String xml) {
  final List<Post> posts = [];
  for (final RegExpMatch item in RegExp(
    r'<item>(.*?)</item>',
    dotAll: true,
  ).allMatches(xml)) {
    final String body = item.group(1) ?? '';
    final String link = _text(body, 'link');
    final String title = _text(body, 'title');
    final String description = _text(body, 'description');
    final String? image =
        RegExp(r'<enclosure[^>]+url="([^"]+)"').firstMatch(body)?.group(1) ??
        RegExp(r'<img[^>]+src="([^"]+)"').firstMatch(description)?.group(1) ??
        RegExp(
          r'<media:thumbnail[^>]+url="([^"]+)"',
        ).firstMatch(body)?.group(1);
    final String author = _text(body, 'author').isNotEmpty
        ? _text(body, 'author')
        : _text(body, 'dc:creator');
    // §925: an RSS portal/audio item is a cover-only
    // partial like the listings below — its detail
    // fetch resolves the real media file.
    final bool rssPortal = link.contains('/portal/view/');
    final bool rssAudio = link.contains('/audio/listen/');
    posts.add(
      Post(
        id: link.hashCode.abs() % 900000000 + 100000000,
        file: rssPortal || rssAudio ? null : image,
        sample: image,
        preview: image,
        width: 1000,
        height: 1000,
        ext: rssAudio
            ? 'mp3'
            : image == null
            ? 'txt'
            : (Uri.tryParse(image)?.path.split('.').last ?? 'jpg'),
        size: 0,
        variants: null,
        tags: {
          'general': const [],
          'artist': [if (author.isNotEmpty) author],
        },
        uploaderId: 0,
        uploaderName: author.isEmpty ? 'Newgrounds' : author,
        createdAt:
            DateTime.tryParse(_text(body, 'pubDate')) ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: Rating.s,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: [
          title,
          description.replaceAll(RegExp(r'<[^>]+>'), ' ').trim(),
        ].where((s) => s.isNotEmpty).join('\n\n'),
        sources: [if (link.isNotEmpty) link],
        pools: null,
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
      ),
    );
  }
  return posts;
}

/// §711 (Okami 2026-12-19 00:11 CST): session confirmed,
/// then Gallery answered 404 — the guest RSS is bot-walled
/// even with the saved session riding along. Signed-in
/// Gallery falls back to the real /social page (HAR
/// newgrounds-home-categories) and reads its submission
/// cards as posts, instead of telling Okami to sign in
/// again right after confirming.
bool newgroundsHasSessionCookie(Map<String, String>? headers) {
  if (headers == null) return false;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() != 'cookie') continue;
    for (final String pair in entry.value.split(';')) {
      final int split = pair.indexOf('=');
      if (split <= 0) continue;
      final String name = pair.substring(0, split).trim().toLowerCase();
      if (pair.substring(split + 1).trim().isEmpty ||
          name.startsWith('cf_') ||
          name.startsWith('__cf') ||
          name.startsWith('_ga') ||
          name.startsWith('_gid') ||
          name.contains('consent')) {
        continue;
      }
      return true;
    }
  }
  return false;
}

/// §821 (Okami 2026-12-20 15:27 CST: Home thumbs still
/// warning tiles on §817): the social card's real img is
/// the medium_views rendition (~1 MB) or, when the art
/// is small enough, the images/ original itself (up to
/// ~14 MB); the ngImageViewer script beside it carries
/// the other tier JSON-escaped. Preview/sample/file all
/// pointed at the one parsed URL, so a grid burst of
/// multi-MB originals timed out per tile (15s) with no
/// smaller fallback tier to try. Split the tiers: the
/// grid paints medium_views, the detail file stays the
/// images/ original.
({String? preview, String? file}) newgroundsTierUrls(
  String? image,
  String window,
) {
  String? medium;
  String? full;
  final String unescaped = window.replaceAll(r'\/', '/').replaceAll(r'\"', '"');
  // The window can still hold the previous card; tiers
  // of this card share the parsed image's filename.
  final String? stemFile = image == null
      ? null
      : Uri.tryParse(image)?.pathSegments.lastOrNull;
  // §1026 build check: tiers share the stem, not the
  // extension (medium a.webp, original a.png).
  final String? stem = stemFile?.contains('.') == true
      ? stemFile!.substring(0, stemFile.lastIndexOf('.'))
      : stemFile;
  for (final RegExpMatch m in RegExp(
    r'https://art\.ngfiles\.com/(medium_views|images)/[^"\s]+',
  ).allMatches(unescaped)) {
    final String url = m.group(0)!;
    if (stem != null && !url.contains('/$stem.')) continue;
    // Last in the window is this card's own tier.
    if (m.group(1) == 'medium_views') {
      medium = url;
    } else {
      full = url;
    }
  }
  if (image != null && image.contains('/medium_views/')) {
    medium ??= image;
  }
  if (image != null && image.contains('/images/')) {
    full ??= image;
  }
  return (preview: medium ?? image, file: full ?? medium ?? image);
}

/// §1026 (Okami 2026-12-25 20:05 CST: «En newgrounds
/// algunos posts salen cortados», web vs app): an art
/// card whose listing window missed the ngImageViewer
/// tiers kept the cropped card thumbnail as its file
/// (and the 1000x1000 default dimensions), so the
/// detail painted a square centre crop of a wide work.
/// Those cards need their art page read at detail time:
/// the page names the images/ original, the
/// medium_views rendition and the real dimensions
/// (data-smart-scale on the itemprop img). A card that
/// already carries the original with real dimensions
/// never refetches.
bool newgroundsArtNeedsDetail(Post post) {
  if (post.sources.isEmpty) return false;
  final Uri? uri = Uri.tryParse(post.sources.first);
  if (uri == null ||
      !(uri.host == 'newgrounds.com' || uri.host.endsWith('.newgrounds.com')) ||
      !uri.path.startsWith('/art/view/')) {
    return false;
  }
  final String file = (post.file ?? '').toLowerCase();
  return post.file == null ||
      !file.contains('/images/') ||
      (post.width == 1000 && post.height == 1000);
}

/// §1026: the full art a work page itself names —
/// images/ original as file, medium_views as
/// sample/preview, real dimensions from
/// data-smart-scale (or width/height attributes).
/// Null when the page names no art image (bot wall,
/// removed work); the caller keeps the card as listed,
/// never worse.
({String file, String? preview, int? width, int? height})?
newgroundsArtFromPageHtml(String html) {
  final String unescaped = html
      .replaceAll(r'\/', '/')
      .replaceAll(r'\"', '"')
      .replaceAll('&amp;', '&');
  String? full;
  String? medium;
  for (final RegExpMatch m in RegExp(
    r'https://art\.ngfiles\.com/(medium_views|images)/[^"\s<>]+',
  ).allMatches(unescaped)) {
    final String url = m.group(0)!;
    if (m.group(1) == 'medium_views') {
      medium ??= url;
    } else {
      full ??= url;
    }
  }
  final String? file = full ?? medium;
  if (file == null) return null;
  int? width;
  int? height;
  final RegExpMatch? scale = RegExp(
    r'data-smart-scale="(\d+),(\d+)"',
  ).firstMatch(unescaped);
  if (scale != null) {
    width = int.tryParse(scale.group(1) ?? '');
    height = int.tryParse(scale.group(2) ?? '');
  } else {
    final RegExpMatch? img = RegExp(
      r'<img\b[^>]*itemprop="image"[^>]*>',
      caseSensitive: false,
    ).firstMatch(unescaped);
    final String tag = img?.group(0) ?? '';
    width = int.tryParse(
      RegExp(r'\bwidth="(\d+)"').firstMatch(tag)?.group(1) ?? '',
    );
    height = int.tryParse(
      RegExp(r'\bheight="(\d+)"').firstMatch(tag)?.group(1) ?? '',
    );
  }
  return (file: file, preview: medium, width: width, height: height);
}

List<Post> newgroundsPostsFromSocialHtml(String html, {String? section}) {
  final List<Post> posts = [];
  final Set<String> seen = {};
  for (final RegExpMatch match in RegExp(
    r'<a\b[^>]*href="([^"]+)"[^>]*>(.*?)</a>',
    dotAll: true,
    caseSensitive: false,
  ).allMatches(html)) {
    String href = (match.group(1) ?? '').replaceAll('&amp;', '&');
    if (href.startsWith('/')) href = 'https://www.newgrounds.com$href';
    final Uri? uri = Uri.tryParse(href);
    if (uri == null ||
        !(uri.host == 'newgrounds.com' ||
            uri.host.endsWith('.newgrounds.com'))) {
      continue;
    }
    if (!RegExp(
      r'^/(portal/view/\d+|art/view/[^/]+/[^/]+|audio/listen/\d+)',
    ).hasMatch(uri.path)) {
      continue;
    }
    final String link = 'https://${uri.host}${uri.path}';
    if (!seen.add(link)) continue;
    // §765 (Okami 2026-12-20 00:29 CST, HAR
    // newgrounds-home-categories): the real image sits
    // BEFORE the title anchor (medium_views img +
    // ngImageViewer script), often >1500 chars away,
    // and the ±1500 window picked the theme/logo img
    // or nothing — NG placeholder / ⚠ cards. Prefer
    // an img inside the anchor (portal featured
    // picon), else the nearest preceding ngfiles img,
    // never themes/avatar/logo.
    bool usableImage(String src) {
      final String lower = src.toLowerCase();
      return !src.startsWith('data:') &&
          !lower.contains('avatar') &&
          !lower.contains('logo') &&
          !lower.contains('/themes/') &&
          !lower.contains('user-icon') &&
          !lower.endsWith('.svg');
    }

    String? image;
    int? imgWidth;
    int? imgHeight;
    void noteScale(String tag) {
      final RegExpMatch? scale = RegExp(
        r'data-smart-scale="(\d+),(\d+)"',
      ).firstMatch(tag);
      imgWidth = int.tryParse(scale?.group(1) ?? '');
      imgHeight = int.tryParse(scale?.group(2) ?? '');
    }

    for (final RegExpMatch img in RegExp(
      r'<img\b[^>]*src="([^"]+)"[^>]*>',
      caseSensitive: false,
    ).allMatches(match.group(2) ?? '')) {
      final String src = img.group(1) ?? '';
      if (!usableImage(src)) continue;
      image = src.startsWith('//') ? 'https:$src' : src;
      noteScale(img.group(0) ?? '');
      break;
    }
    final int windowFrom = (match.start - 12000).clamp(0, html.length);
    final String window = html.substring(windowFrom, match.start);
    if (image == null) {
      final String before = window;
      for (final RegExpMatch img in RegExp(
        r'<img\b[^>]*src="([^"]+)"[^>]*>',
        caseSensitive: false,
      ).allMatches(before)) {
        final String src = img.group(1) ?? '';
        if (!usableImage(src)) continue;
        final String lower = src.toLowerCase();
        if (lower.contains('ngfiles.com') || lower.contains('ungrounded.net')) {
          image = src.startsWith('//') ? 'https:$src' : src;
          noteScale(img.group(0) ?? '');
        }
      }
    }
    String title = newgroundsDecodeEntities(
      (match.group(2) ?? '').replaceAll(RegExp(r'<[^>]+>'), ' '),
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.isEmpty) {
      title = newgroundsDecodeEntities(
        RegExp(
              r'alt="([^"]+)"',
              caseSensitive: false,
            ).firstMatch(match.group(2) ?? '')?.group(1)?.trim() ??
            '',
      );
    }
    if (title.isEmpty) {
      title = uri.pathSegments.last.replaceAll('-', ' ').trim();
    }
    // §874 (HAR cards 2026-12-21): the card itself
    // names its author («By X» / «by <strong>X</strong>»),
    // its E/T/M/A rating icon and, for portal cards,
    // its star score. Reading them from the card beats
    // the subdomain scan and stops every card painting
    // as Rating.s. The anchor title attribute is the
    // clean title (the inner text carries By/score).
    final String inner = match.group(2) ?? '';
    final String? titleAttr = RegExp(
      r'title="([^"]+)"',
    ).firstMatch(match.group(0) ?? '')?.group(1);
    if (titleAttr != null && titleAttr.trim().isNotEmpty) {
      title = newgroundsDecodeEntities(titleAttr).trim();
    }
    String? author = newgroundsDecodeEntities(
      RegExp(
            r'<span>\s*By\s+([^<]+)</span>',
            caseSensitive: false,
          ).firstMatch(inner)?.group(1)?.trim() ??
          RegExp(
            r'by\s*<strong>([^<]+)</strong>',
            caseSensitive: false,
          ).firstMatch(inner)?.group(1)?.trim() ??
          '',
    );
    if (author.isEmpty) author = null;
    final Rating rating = switch (RegExp(
      r'rated-([etma])\b',
    ).firstMatch(inner)?.group(1)) {
      'a' => Rating.e,
      'm' || 't' => Rating.q,
      _ => Rating.s,
    };
    final double? starScore = double.tryParse(
      RegExp(r'Score:\s*([\d.]+)/').firstMatch(inner)?.group(1) ?? '',
    );
    // §765: art author lives in the path
    // (art/view/<author>/<slug>); the old subdomain
    // scan found www/favorites and fell back to
    // «Newgrounds» for every card.
    if (author == null &&
        uri.pathSegments.length >= 3 &&
        uri.pathSegments[0] == 'art' &&
        uri.pathSegments[1] == 'view') {
      author = uri.pathSegments[2];
    } else if (author == null) {
      final int to = (match.end + 1500).clamp(0, html.length);
      final String segment = html.substring(match.start, to);
      for (final RegExpMatch user in RegExp(
        r'https?://([A-Za-z0-9_-]+)\.newgrounds\.com(/[^"]*)?"',
      ).allMatches(segment)) {
        final String name = user.group(1) ?? '';
        final String rest = user.group(2) ?? '';
        if (name == 'www' || rest.startsWith('/favorites')) continue;
        author = name;
        break;
      }
    }
    // §925 (Okami 2026-12-22 11:41/11:43 CST, §923–
    // §924 on the phone): a movie/podcast card kept
    // its cover webp as file+ext (§874: no player
    // route was captured), so the detail painted the
    // thumbnail/avatar as an image — no player, no
    // audio bar. Movie/audio cards are cover-only
    // partials now (file null, real ext, cover in
    // sample/preview) and the detail fetch resolves
    // the media file the portal/audio page names,
    // the FurAffinity partial pattern. A game card
    // is web content: file is the portal page itself
    // so Open launches the game, never its cover.
    final bool portal = uri.path.startsWith('/portal/view/');
    final bool audio = uri.path.startsWith('/audio/listen/');
    final bool game = section == 'games';
    posts.add(
      Post(
        id: link.hashCode.abs() % 900000000 + 100000000,
        file: game
            ? link
            : portal || audio
            ? null
            : newgroundsTierUrls(image, window).file,
        sample: newgroundsTierUrls(image, window).preview,
        preview: newgroundsTierUrls(image, window).preview,
        width: imgWidth ?? 1000,
        height: imgHeight ?? 1000,
        ext: game
            ? 'swf'
            : section == 'movies'
            ? 'mp4'
            : audio
            ? 'mp3'
            : image == null
            ? 'txt'
            : (Uri.tryParse(image)?.path.split('.').last ?? 'jpg'),
        size: 0,
        variants: null,
        tags: {
          'general': [
            if (section != null) 'newgrounds:$section',
            if (section == 'movies') 'video',
            if (section == 'music' ||
                section == 'voice' ||
                section == 'podcasts' ||
                uri.path.startsWith('/audio/listen/'))
              'audio',
            if (section == 'comics') 'comic',
          ],
          'artist': [if (author != null && author != 'www') author],
        },
        uploaderId: 0,
        uploaderName: author == null || author == 'www' ? 'Newgrounds' : author,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        updatedAt: null,
        score: starScore == null ? 0 : (starScore * 100).round(),
        vote: null,
        isDeleted: false,
        rating: rating,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: title,
        sources: [link],
        pools: null,
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
      ),
    );
    if (posts.length >= 60) break;
  }
  return posts;
}

/// §874 (Okami 2026-12-21 17:09 CST): Newgrounds has
/// no Home/Hot of everything — each section has its
/// own browse (newest) and popular (views) listing, so
/// Home/Hot are built by combining the sections, fitted
/// into the Gallery categories that already exist
/// (All/Image/Video/Music/Reading/Web, no new ones):
/// Art→Image, Movies→Video, Games→Web,
/// Music+Voice+Podcasts→Music, and Comics→Pools
/// (never a Gallery category). Routes, filters and
/// page sizes are the HARs Okami captured that day
/// (home/hot art, comics, movies, games, music, voice,
/// podcasts): browse/popular with interval=all,
/// sort=date|views, genre=0, artist-type=approved
/// where the site sends it, offset paging with
/// inner=1 (28 art/comics, 20 movies/games, 30 audio).
class NewgroundsSection {
  const NewgroundsSection({
    required this.key,
    required this.category,
    required this.pageSize,
    required this.homePath,
    required this.hotPath,
    required this.query,
  });

  /// Section key; also the `newgrounds:<key>` tag.
  final String key;

  /// Existing Gallery category token this section
  /// fits into (`image`, `video`, `music`, `web`), or
  /// `pools` for Comics.
  final String category;
  final int pageSize;
  final String homePath;
  final String hotPath;

  /// Filter query the site itself sends (without the
  /// sort, which differs Home vs Hot).
  final String query;

  String url({required bool hot, required int page, bool nsfwHidden = false}) {
    final String path = hot ? hotPath : homePath;
    final String sort = hot ? 'views' : 'date';
    final String offset = page > 1
        ? '&offset=${(page - 1) * pageSize}&inner=1'
        : '';
    // §1202 (Okami 2026-12-30 12:57 CST: «no esta
    // mostrando el contenido nsfw», app Image grid vs
    // Browse Art Latest with E/T/M/A lit and the two
    // Adult cards first): the listings never sent the
    // site's own rating filter, so the site answered
    // its default suitabilities=etm and Adult cards
    // never arrived even signed in with NSFW on. The
    // E/T/M/A toggles are `suitabilities` (etm/etma);
    // send etma only when the app NSFW switch allows
    // it, etm when hidden — the toggle stays local,
    // never written to the account. Guest etma is
    // emptied by the site itself (Adult needs the
    // account), so no adult leaks to guest.
    return 'https://www.newgrounds.com$path'
        '?$query&sort=$sort'
        '&suitabilities=${newgroundsSuitabilities(nsfwHidden: nsfwHidden)}'
        '$offset';
  }
}

/// §1202: the site's E/T/M/A rating filter value for
/// the app NSFW switch (see [NewgroundsSection.url]).
String newgroundsSuitabilities({required bool nsfwHidden}) =>
    nsfwHidden ? 'etm' : 'etma';

const List<NewgroundsSection> newgroundsSections = [
  NewgroundsSection(
    key: 'art',
    category: 'image',
    pageSize: 28,
    homePath: '/art/browse',
    hotPath: '/art/popular',
    query: 'type=all&interval=all&genre=0&artist-type=approved',
  ),
  NewgroundsSection(
    key: 'movies',
    category: 'video',
    pageSize: 20,
    homePath: '/movies/browse',
    hotPath: '/movies/popular',
    query: 'interval=all&genre=0',
  ),
  NewgroundsSection(
    key: 'games',
    category: 'web',
    pageSize: 20,
    homePath: '/games/browse',
    hotPath: '/games/popular',
    query: 'interval=all&genre=0',
  ),
  NewgroundsSection(
    key: 'music',
    category: 'music',
    pageSize: 30,
    homePath: '/audio/browse',
    hotPath: '/audio/popular',
    query: 'type=1&interval=all&genre=0&artist-type=approved',
  ),
  NewgroundsSection(
    key: 'voice',
    category: 'music',
    pageSize: 30,
    homePath: '/audio/browse',
    hotPath: '/audio/popular',
    query: 'type=3&interval=all&genre=0&artist-type=approved',
  ),
  NewgroundsSection(
    key: 'podcasts',
    category: 'music',
    pageSize: 30,
    homePath: '/audio/browse',
    hotPath: '/audio/popular',
    query: 'type=4&interval=all&genre=0&artist-type=approved',
  ),
  NewgroundsSection(
    key: 'comics',
    category: 'pools',
    pageSize: 28,
    homePath: '/art/browse',
    hotPath: '/art/popular',
    query: 'type=comics&interval=all&genre=0&artist-type=approved',
  ),
];

/// Sections behind one Gallery category token; `all`
/// (or no token) is every Gallery section combined —
/// Comics stay out, they live in Pools (§874).
List<NewgroundsSection> newgroundsSectionsForCategory(String? category) {
  if (category == null || category == 'all') {
    return [
      for (final NewgroundsSection section in newgroundsSections)
        if (section.category != 'pools') section,
    ];
  }
  return [
    for (final NewgroundsSection section in newgroundsSections)
      if (section.category == category) section,
  ];
}

/// §874: interleave the section listings round-robin
/// so combined Home/Hot really mixes every section
/// instead of painting one section's whole page first;
/// duplicates (same canonical link) keep first place.
List<Post> newgroundsInterleave(List<List<Post>> listings) {
  final List<Post> out = [];
  final Set<String> seen = {};
  final int longest = listings.fold(
    0,
    (int max, List<Post> list) => list.length > max ? list.length : max,
  );
  for (int i = 0; i < longest; i++) {
    for (final List<Post> list in listings) {
      if (i >= list.length) continue;
      final Post post = list[i];
      final String link = post.sources.isEmpty
          ? '${post.id}'
          : post.sources.first;
      if (seen.add(link)) out.add(post);
    }
  }
  return out;
}

/// §925: a Newgrounds portal/audio list card is a
/// cover-only partial until its detail fetch resolves
/// the media file (movie mp4, podcast/music mp3, or
/// a game swf/zip from an unsectioned search/feed
/// card). Art/comics cards carry their file already
/// and games carry the portal page, so neither is
/// partial.
bool isNewgroundsPartialPost(Post post) {
  if (post.file != null || post.sources.isEmpty) return false;
  final Uri? uri = Uri.tryParse(post.sources.first);
  if (uri == null) return false;
  final String host = uri.host.toLowerCase();
  if (host != 'newgrounds.com' && !host.endsWith('.newgrounds.com')) {
    return false;
  }
  return uri.path.startsWith('/portal/view/') ||
      uri.path.startsWith('/audio/listen/');
}

/// §925: the media file a portal/audio page itself
/// names. The site's player is fed by an
/// embed_controller JSON in the page whose `url` is
/// the uploads.ungrounded.net (movie/game) or
/// audio.ngfiles.com (audio) file; <source> and
/// og:video name the same file on some layouts.
/// Ranked so a sampled .1080p.mp4 beats the .mov
/// original the native player cannot type, and an
/// mp3 on the audio CDN beats any stray audio.
/// Null when the page names no media (bot wall,
/// removed submission) — the caller errors honestly
/// with Retry instead of painting the cover.
({String url, String ext})? newgroundsMediaFromPageHtml(
  String html, {
  required bool audio,
}) {
  final String unescaped = html
      .replaceAll(r'\/', '/')
      .replaceAll(r'\"', '"')
      .replaceAll('&amp;', '&');
  final List<({String url, String ext, int rank})> candidates = [];
  for (final RegExpMatch match in RegExp(
    r'''https?://[^\s"'<>\\]+?\.(mp4|webm|mov|m4v|mp3|ogg|swf|zip)(?:\?[^\s"'<>\\]*)?''',
    caseSensitive: false,
  ).allMatches(unescaped)) {
    final String url = match.group(0)!;
    final String ext = match.group(1)!.toLowerCase();
    final String host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    final bool siteCdn =
        host == 'ungrounded.net' ||
        host.endsWith('.ungrounded.net') ||
        host == 'ngfiles.com' ||
        host.endsWith('.ngfiles.com');
    if (!siteCdn) continue;
    final int rank = audio
        ? switch (ext) {
            'mp3' => host.startsWith('audio.') ? 0 : 1,
            'ogg' => 2,
            _ => 9,
          }
        : switch (ext) {
            'mp4' =>
              url.contains('.1080p.')
                  ? 0
                  : url.contains('.720p.')
                  ? 1
                  : 2,
            'webm' => 3,
            'mov' || 'm4v' => 4,
            'swf' => 5,
            'zip' => 6,
            _ => 9,
          };
    if (rank < 9) candidates.add((url: url, ext: ext, rank: rank));
  }
  if (candidates.isEmpty) return null;
  candidates.sort((a, b) => a.rank.compareTo(b.rank));
  final ({String url, String ext, int rank}) best = candidates.first;
  return (url: best.url, ext: best.ext);
}

/// §925: the portal's own video JSON
/// (`/portal/video/<id>`, the route its player and
/// every extractor read) names the sampled mp4
/// sources by resolution. Pick the highest mp4;
/// keep every source as a variant. Null when the
/// answer names none (Flash-era movie, game, or a
/// shape change) so the page leg still runs.
({String url, String ext, Map<String, String?>? variants})?
newgroundsMediaFromVideoJson(Object? data) {
  if (data is! Map) return null;
  final Object? sources = data['sources'];
  final List<({String label, String url, int height})> found = [];
  void note(String label, Object? value) {
    // The site's shape is sources: {"1080p":
    // [{"type": "video/mp4", "src": …}, …]}.
    if (value is List) {
      for (final Object? entry in value) {
        note(label, entry);
      }
      return;
    }
    final String url = switch (value) {
      final String s => s.trim(),
      final Map m => '${m['url'] ?? m['src'] ?? m['file'] ?? ''}'.trim(),
      _ => '',
    };
    if (!url.startsWith('http')) return;
    final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    if (!path.endsWith('.mp4') && !path.endsWith('.webm')) return;
    final int height =
        int.tryParse(RegExp(r'(\d+)').firstMatch(label)?.group(1) ?? '') ??
        int.tryParse(RegExp(r'\.(\d+)p\.').firstMatch(path)?.group(1) ?? '') ??
        0;
    found.add((label: label, url: url, height: height));
  }

  if (sources is Map) {
    for (final MapEntry entry in sources.entries) {
      note('${entry.key}', entry.value);
    }
  } else if (sources is List) {
    for (final Object? entry in sources) {
      note('', entry);
    }
  }
  if (found.isEmpty) return null;
  found.sort((a, b) => b.height.compareTo(a.height));
  final ({String label, String url, int height}) best = found.first;
  return (
    url: best.url,
    ext: best.url.toLowerCase().contains('.webm') ? 'webm' : 'mp4',
    variants: found.length < 2
        ? null
        : {
            for (final ({String label, String url, int height}) source in found)
              (source.height > 0 ? '${source.height}p' : source.label):
                  source.url,
          },
  );
}

/// §938 (Okami 2026-12-23 20:13–20:14 CST): Newgrounds
/// has no heart-like; it has the 0–5 star vote (half
/// stars in the site CSS served by the listing HARs:
/// star-bar inputs valued 1–10, star-blam apart) and a
/// separate fave. Okami's design: the heart equals
/// voting 5 stars on the account. The served HARs are
/// listings only — no detail/vote request — so the vote
/// route is never guessed: the form the work's own page
/// serves is discovered and submitted as-is, hidden
/// fields (CSRF included) riding along unread.
class NewgroundsVoteForm {
  const NewgroundsVoteForm({
    required this.action,
    required this.method,
    required this.fields,
    required this.voteField,
    required this.valuesByStars,
    required this.currentStars,
    this.csrfToken,
  });

  final String action;
  final String method;
  final Map<String, String> fields;
  final String voteField;

  /// Star value (0–5, halves) -> the raw input value
  /// the site's form expects for it.
  final Map<double, String> valuesByStars;

  /// The account's current vote when the page marks it
  /// checked; null when unvoted or unmarked.
  final double? currentStars;

  /// §975: page CSRF token (hidden field or csrf-token
  /// meta) for the X-CSRF-TOKEN header; never logged.
  final String? csrfToken;

  Map<String, String>? fieldsFor(double stars) {
    final String? raw = valuesByStars[stars];
    if (raw == null) return null;
    return {...fields, voteField: raw};
  }
}

/// §1179 (Okami 2026-12-30 09:11 CST: «En newgrounds
/// no se actualizan los favoritos al dar like»): the
/// heart is the 5-star vote (§938), but Favorites
/// reads the site's separate fave list, so a liked
/// work never appeared there. When the work page
/// itself serves a favourite form, submit that form
/// as-is after the 5-star vote — never a guessed
/// fave route. No form served: the caller logs
/// `leg=fave outcome=no-form` and the app-side
/// Favorites merge of known 5-star votes covers the
/// list until a HAR of faving one work lands.
class NewgroundsFavoriteForm {
  const NewgroundsFavoriteForm({
    required this.action,
    required this.method,
    required this.fields,
    required this.alreadyFavorited,
    this.csrfToken,
  });

  final String action;
  final String method;
  final Map<String, String> fields;

  /// The served form is the remove/unfavourite form:
  /// the work is already in the account favourites.
  final bool alreadyFavorited;
  final String? csrfToken;
}

/// §1374 (Okami 2027-01-01 10:49 CST, Android):
/// vote 5 ok but `leg=fave outcome=no-form` — the
/// signed work page served no literal
/// /favorites/<kind>/<id>/favorite the §1203 parser
/// recognised. Counts only, never ids/values: the
/// next no-form log says which shape the page did
/// serve (escaped route, fave button, data attrs).
String newgroundsFavoriteDiagnostics(String html) {
  final String flat = _ngFlattenRoutes(html);
  final int routes = RegExp(
    r'/favorites/([a-z][a-z-]*)/(\d+)/favorite',
  ).allMatches(flat).where((m) => m.group(1) != 'users').length;
  final int buttons = RegExp(
    r'fave[-_]btn|favou?rite[-_]btn',
    caseSensitive: false,
  ).allMatches(flat).length;
  final int dataAttrs = RegExp(
    r'data-(?:fave|favorite|favourite)[-_](?:type|kind|id)',
    caseSensitive: false,
  ).allMatches(flat).length;
  return 'routes=$routes faveBtn=$buttons '
      'dataFave=$dataAttrs csrf=${_ngCsrfMeta(html) != null}';
}

/// Routes inside JSON/script arrive slash-escaped
/// (\/favorites\/…) or entity-encoded; flatten
/// both so one regex sees every served shape.
String _ngFlattenRoutes(String html) =>
    newgroundsDecodeEntities(html).replaceAll(r'\/', '/');

NewgroundsFavoriteForm? newgroundsFavoriteFormFromPageHtml(
  String html, {
  required String pageUrl,
}) {
  // §1203 HAR (Okami 2026-12-30 13:01 CST, values
  // redacted): POST /favorites/<kind>/<id>/favorite
  // favourites and DELETE same unfavourites on
  // www.newgrounds.com, no body, X-CSRF-TOKEN +
  // X-Requested-With, JSON {active, fave_type:
  // "favorite"}. The work page serves that route; it
  // wins over generic form discovery. Kind segment is
  // taken from the served route, never guessed.
  // §1374: the route may ride slash-escaped in a
  // script/JSON blob, a users/follow route may come
  // first, and recommendation cards may carry other
  // works' routes — score every match by its tight
  // button context (the §1234 follow rule), skip
  // users/0, and only fall back to a lone distinct
  // kind/id; several unshaped routes = no form,
  // never a guessed POST at another work.
  final String flat = _ngFlattenRoutes(html);
  final List<RegExpMatch> harMatches =
      RegExp(r'/favorites/([a-z][a-z-]*)/(\d+)/favorite')
          .allMatches(flat)
          .where((m) => m.group(1) != 'users' && m.group(2) != '0')
          .toList();
  RegExpMatch? harRoute;
  int bestScore = -1;
  for (final RegExpMatch m in harMatches) {
    final int tagStart = flat.lastIndexOf('<', m.start);
    final int s = tagStart >= 0 && m.start - tagStart < 300
        ? tagStart
        : (m.start > 120 ? m.start - 120 : 0);
    final int e = m.end + 80 > flat.length ? flat.length : m.end + 80;
    final String ctx = flat.substring(s, e).toLowerCase();
    int score = 0;
    if (ctx.contains('fave-btn') || ctx.contains('favorite-btn')) {
      score += 4;
    }
    if (ctx.contains('>favorite<') ||
        ctx.contains('>favourite<') ||
        ctx.contains('>fave<')) {
      score += 4;
    }
    if (ctx.contains('data-url') || ctx.contains('data-action')) {
      score += 2;
    }
    if (ctx.contains('<button') || ctx.contains('<a ')) score += 1;
    if (score > bestScore) {
      bestScore = score;
      harRoute = m;
    }
  }
  if (bestScore <= 0 &&
      harMatches.map((m) => '${m.group(1)}/${m.group(2)}').toSet().length !=
          1) {
    harRoute = null;
  }
  if (harRoute != null) {
    final int tagStart = flat.lastIndexOf('<', harRoute.start);
    final int start = tagStart >= 0 && harRoute.start - tagStart < 300
        ? tagStart
        : (harRoute.start > 120 ? harRoute.start - 120 : 0);
    final int end = harRoute.end + 80 > flat.length
        ? flat.length
        : harRoute.end + 80;
    final String context = flat.substring(start, end).toLowerCase();
    final bool already =
        context.contains('data-active="true"') ||
        context.contains("data-active='true'") ||
        RegExp(
          r'class="[^"]*\b(active|favorited|favourited|selected)\b',
        ).hasMatch(context) ||
        context.contains('unfavorite') ||
        context.contains('unfavourite');
    return NewgroundsFavoriteForm(
      action:
          'https://www.newgrounds.com/favorites/'
          '${harRoute.group(1)}/${harRoute.group(2)}/favorite',
      method: already ? 'DELETE' : 'POST',
      fields: const {},
      alreadyFavorited: already,
      csrfToken: _ngCsrfMeta(html),
    );
  }
  // §1374: a fave button that names its kind/id in
  // data attributes instead of a literal route —
  // both segments are page-served, the route shape
  // is the §1203 HAR one, nothing is guessed.
  for (final RegExpMatch m in RegExp(
    r'<(?:button|a)\b([^>]*)>(.*?)</(?:button|a)>',
    dotAll: true,
    caseSensitive: false,
  ).allMatches(flat)) {
    final Map<String, String> a = _ngAttrs(m.group(1) ?? '');
    final String haystack = '${m.group(1)} ${m.group(2)}'.toLowerCase();
    if (!RegExp(r'favou?rite|\bfave\b').hasMatch(haystack)) continue;
    final String kind =
        a['data-fave-type'] ??
        a['data-favorite-type'] ??
        a['data-favourite-type'] ??
        a['data-fave-kind'] ??
        a['data-type'] ??
        '';
    final String id =
        a['data-fave-id'] ??
        a['data-favorite-id'] ??
        a['data-favourite-id'] ??
        a['data-id'] ??
        '';
    if (!RegExp(r'^[a-z][a-z-]*$').hasMatch(kind) ||
        kind == 'users' ||
        !RegExp(r'^\d+$').hasMatch(id) ||
        id == '0') {
      continue;
    }
    final bool already =
        a['data-active'] == 'true' ||
        RegExp(
          r'\b(active|favorited|favourited|selected)\b',
        ).hasMatch((a['class'] ?? '').toLowerCase()) ||
        haystack.contains('unfavorite') ||
        haystack.contains('unfavourite');
    return NewgroundsFavoriteForm(
      action: 'https://www.newgrounds.com/favorites/$kind/$id/favorite',
      method: already ? 'DELETE' : 'POST',
      fields: const {},
      alreadyFavorited: already,
      csrfToken: _ngCsrfMeta(html),
    );
  }
  for (final RegExpMatch formMatch in RegExp(
    r'<form\b([^>]*)>(.*?)</form>',
    dotAll: true,
    caseSensitive: false,
  ).allMatches(html)) {
    final String formAttrs = formMatch.group(1) ?? '';
    final String body = formMatch.group(2) ?? '';
    // The vote form is never the favourite form.
    if (body.contains('vote-input') ||
        body.contains('star-bar') ||
        body.contains('star-blam')) {
      continue;
    }
    final String haystack = '$formAttrs $body'.toLowerCase();
    final bool favoriteShaped = RegExp(
      r'favou?rite|\bfave\b|fav[-_]btn|add[-_]fav',
    ).hasMatch(haystack);
    if (!favoriteShaped) continue;
    final bool already = RegExp(
      r'unfavou?rite|remove from favou?rites|favou?rited',
    ).hasMatch(haystack);
    final Map<String, String> fields = {};
    for (final RegExpMatch m in RegExp(
      r'<input\b[^>]*>',
      caseSensitive: false,
    ).allMatches(body)) {
      final Map<String, String> input = _ngAttrs(m.group(0)!);
      final String name = input['name'] ?? '';
      final String type = (input['type'] ?? '').toLowerCase();
      if (name.isEmpty) continue;
      if (type == 'hidden' ||
          type == 'text' ||
          type == '' ||
          ((type == 'checkbox' || type == 'radio') &&
              input.containsKey('checked'))) {
        fields[name] = input['value'] ?? '';
      }
    }
    // A submit button's name/value rides along when the
    // form serves one, like a browser submit.
    for (final RegExpMatch m in RegExp(
      r'<(?:button|input)\b[^>]*>',
      caseSensitive: false,
    ).allMatches(body)) {
      final Map<String, String> a = _ngAttrs(m.group(0)!);
      final String type = (a['type'] ?? '').toLowerCase();
      final String name = a['name'] ?? '';
      if (name.isNotEmpty &&
          (type == 'submit' || type == 'image') &&
          !fields.containsKey(name)) {
        fields[name] = a['value'] ?? '';
      }
    }
    final Map<String, String> attrs = _ngAttrs(formAttrs);
    final String rawAction =
        attrs['action'] ?? attrs['data-action'] ?? attrs['data-url'] ?? '';
    String? csrf =
        fields['_token'] ??
        fields['csrf_token'] ??
        fields['authenticity_token'];
    if (csrf == null || csrf.isEmpty) {
      for (final RegExpMatch m in RegExp(
        r'<meta\b[^>]*>',
        caseSensitive: false,
      ).allMatches(html)) {
        final Map<String, String> a = _ngAttrs(m.group(0)!);
        if ((a['name'] ?? '').toLowerCase() == 'csrf-token' &&
            (a['content'] ?? '').isNotEmpty) {
          csrf = a['content'];
          break;
        }
      }
    }
    return NewgroundsFavoriteForm(
      action: rawAction.isEmpty
          ? pageUrl
          : Uri.parse(pageUrl).resolve(rawAction).toString(),
      method: (attrs['method'] ?? 'post').toUpperCase(),
      fields: fields,
      alreadyFavorited: already,
      csrfToken: (csrf == null || csrf.isEmpty) ? null : csrf,
    );
  }
  return null;
}

/// §1201 (Okami 2026-12-30 12:54 CST: «En newgrounds
/// el artista no tiene el boton de follow, solo el de
/// suscribe»): Subscribe is the local tag subscription;
/// the real account Follow (fan) was never wired, so
/// ArtistFollowButton hid itself. Like the vote/fave
/// (§938/§1179) the route is never guessed: the follow
/// form/button the artist profile page itself serves
/// is discovered and submitted as-is. No form served:
/// honest error naming the HAR that unblocks it.
class NewgroundsFollowForm {
  const NewgroundsFollowForm({
    required this.action,
    required this.method,
    required this.fields,
    required this.alreadyFollowing,
    this.csrfToken,
  });
  final String action;
  final String method;
  final Map<String, String> fields;
  final bool alreadyFollowing;
  final String? csrfToken;
}

bool _ngFollowShaped(String haystack) {
  final String cleaned = haystack
      .toLowerCase()
      .replaceAll('followers', '')
      .replaceAll('following list', '');
  return RegExp(
    r'unfollow|\bfollow\b|become a fan|remove fan|\bunfan\b|fan[-_]btn|follow[-_]btn',
  ).hasMatch(cleaned);
}

bool _ngAlreadyFollowing(String haystack) => RegExp(
  r'unfollow|remove fan|\bunfan\b|>\s*following\s*<',
).hasMatch(haystack.toLowerCase());

String? _ngCsrfMeta(String html) {
  for (final RegExpMatch m in RegExp(
    r'<meta\b[^>]*>',
    caseSensitive: false,
  ).allMatches(html)) {
    final Map<String, String> a = _ngAttrs(m.group(0)!);
    if ((a['name'] ?? '').toLowerCase() == 'csrf-token' &&
        (a['content'] ?? '').isNotEmpty) {
      return a['content'];
    }
  }
  return null;
}

NewgroundsFollowForm? newgroundsFollowFormFromPageHtml(
  String html, {
  required String pageUrl,
}) {
  // §1201 HAR (Okami 2026-12-30 12:59 CST, values
  // redacted): the real route is
  // POST /favorites/users/<id>/follow to follow and
  // DELETE same to unfollow on www.newgrounds.com,
  // X-CSRF-TOKEN + X-Requested-With, no body, JSON
  // {active: bool, fave_type: "follow"}. The profile
  // page serves that route (button data-url/action);
  // it wins over the generic form discovery below,
  // whose favourite veto used to skip it.
  // §1234 (Okami 2026-12-30 16:18 CST: follow refused
  // HTTP 404 on PC): the first route match in a profile
  // page is not necessarily the artist's own button —
  // templates and other users' follow routes ride in
  // the same HTML, and POSTing a placeholder/other id
  // is exactly a 404. Score every match by its button
  // context, skip id 0, and only fall back to a lone
  // distinct id; several unshaped ids = no form, never
  // a guessed POST.
  final List<RegExpMatch> harMatches = RegExp(
    r'/favorites/users/(\d+)/follow',
  ).allMatches(html).where((m) => m.group(1) != '0').toList();
  RegExpMatch? harRoute;
  int bestScore = -1;
  for (final RegExpMatch m in harMatches) {
    // Tight context: the tag holding the route plus the
    // label right after it, so a nearby real button
    // never lends its shape to a template match.
    final int tagStart = html.lastIndexOf('<', m.start);
    final int s = tagStart >= 0 && m.start - tagStart < 300
        ? tagStart
        : (m.start > 120 ? m.start - 120 : 0);
    final int e = m.end + 80 > html.length ? html.length : m.end + 80;
    final String ctx = html.substring(s, e).toLowerCase();
    int score = 0;
    if (ctx.contains('fave-btn') || ctx.contains('follow-btn')) score += 4;
    if (ctx.contains('>follow<') ||
        ctx.contains('>following<') ||
        ctx.contains('become a fan')) {
      score += 4;
    }
    if (ctx.contains('data-url') || ctx.contains('data-action')) score += 2;
    if (ctx.contains('<button') || ctx.contains('<a ')) score += 1;
    if (score > bestScore) {
      bestScore = score;
      harRoute = m;
    }
  }
  if (bestScore <= 0 && harMatches.map((m) => m.group(1)).toSet().length != 1) {
    harRoute = null;
  }
  if (harRoute != null) {
    final int tagStart = html.lastIndexOf('<', harRoute.start);
    final int start = tagStart >= 0 && harRoute.start - tagStart < 300
        ? tagStart
        : (harRoute.start > 120 ? harRoute.start - 120 : 0);
    final int end = harRoute.end + 80 > html.length
        ? html.length
        : harRoute.end + 80;
    final String context = html.substring(start, end).toLowerCase();
    final bool already =
        context.contains('data-active="true"') ||
        context.contains("data-active='true'") ||
        RegExp(
          r'class="[^"]*\b(active|following|selected)\b',
        ).hasMatch(context) ||
        context.contains('>following<') ||
        context.contains('unfollow');
    return NewgroundsFollowForm(
      action:
          'https://www.newgrounds.com/favorites/users/'
          '${harRoute.group(1)}/follow',
      method: already ? 'DELETE' : 'POST',
      fields: const {},
      alreadyFollowing: already,
      csrfToken: _ngCsrfMeta(html),
    );
  }
  for (final RegExpMatch formMatch in RegExp(
    r'<form\b([^>]*)>(.*?)</form>',
    dotAll: true,
    caseSensitive: false,
  ).allMatches(html)) {
    final String formAttrs = formMatch.group(1) ?? '';
    final String body = formMatch.group(2) ?? '';
    if (body.contains('vote-input') ||
        body.contains('star-bar') ||
        RegExp(
          r'favou?rite|\bfave\b',
        ).hasMatch('$formAttrs $body'.toLowerCase())) {
      continue;
    }
    final String haystack = '$formAttrs $body';
    if (!_ngFollowShaped(haystack)) continue;
    final Map<String, String> fields = {};
    for (final RegExpMatch m in RegExp(
      r'<(?:input|button)\b[^>]*>',
      caseSensitive: false,
    ).allMatches(body)) {
      final Map<String, String> a = _ngAttrs(m.group(0)!);
      final String name = a['name'] ?? '';
      final String type = (a['type'] ?? '').toLowerCase();
      if (name.isEmpty || fields.containsKey(name)) continue;
      if (type == 'hidden' ||
          type == 'text' ||
          type == '' ||
          type == 'submit' ||
          type == 'image' ||
          ((type == 'checkbox' || type == 'radio') &&
              a.containsKey('checked'))) {
        fields[name] = a['value'] ?? '';
      }
    }
    final Map<String, String> attrs = _ngAttrs(formAttrs);
    final String rawAction =
        attrs['action'] ?? attrs['data-action'] ?? attrs['data-url'] ?? '';
    String? csrf =
        fields['_token'] ??
        fields['csrf_token'] ??
        fields['authenticity_token'] ??
        _ngCsrfMeta(html);
    return NewgroundsFollowForm(
      action: rawAction.isEmpty
          ? pageUrl
          : Uri.parse(pageUrl).resolve(rawAction).toString(),
      method: (attrs['method'] ?? 'post').toUpperCase(),
      fields: fields,
      alreadyFollowing: _ngAlreadyFollowing(haystack),
      csrfToken: (csrf == null || csrf.isEmpty) ? null : csrf,
    );
  }
  // Ajax button/link shape: data-url/data-action the
  // page's own script posts to, CSRF from the meta.
  for (final RegExpMatch m in RegExp(
    r'<(?:button|a)\b([^>]*)>(.*?)</(?:button|a)>',
    dotAll: true,
    caseSensitive: false,
  ).allMatches(html)) {
    final Map<String, String> a = _ngAttrs(m.group(1) ?? '');
    final String rawAction = a['data-action'] ?? a['data-url'] ?? '';
    if (rawAction.isEmpty) continue;
    final String haystack = '${m.group(1)} ${m.group(2)} $rawAction';
    if (!_ngFollowShaped(haystack)) continue;
    final String? csrf = _ngCsrfMeta(html);
    return NewgroundsFollowForm(
      action: Uri.parse(pageUrl).resolve(rawAction).toString(),
      method: (a['data-method'] ?? a['method'] ?? 'post').toUpperCase(),
      fields: const {},
      alreadyFollowing: _ngAlreadyFollowing(haystack),
      csrfToken: csrf,
    );
  }
  return null;
}

Map<String, String> _ngAttrs(String tag) {
  final Map<String, String> attrs = {};
  for (final RegExpMatch m in RegExp(
    r'''([\w:-]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+)))?''',
  ).allMatches(tag)) {
    final String name = (m.group(1) ?? '').toLowerCase();
    if (name.isEmpty || name == 'input' || name == 'form') continue;
    attrs[name] = newgroundsDecodeEntities(
      m.group(2) ?? m.group(3) ?? m.group(4) ?? '',
    );
  }
  return attrs;
}

/// The vote form a Newgrounds work page serves, or null
/// when the page names none (guest, bot wall, layout
/// change) — the caller then errors honestly and the
/// vote HAR is what unblocks it, never a guessed route.
NewgroundsVoteForm? newgroundsVoteFormFromPageHtml(
  String html, {
  required String pageUrl,
}) {
  for (final RegExpMatch formMatch in RegExp(
    r'<form\b([^>]*)>(.*?)</form>',
    dotAll: true,
    caseSensitive: false,
  ).allMatches(html)) {
    final String formAttrs = formMatch.group(1) ?? '';
    final String body = formMatch.group(2) ?? '';
    final bool voteShaped =
        body.contains('vote-input') ||
        body.contains('star-bar') ||
        body.contains('star-blam');
    final List<Map<String, String>> inputs = [
      for (final RegExpMatch m in RegExp(
        r'<input\b[^>]*>',
        caseSensitive: false,
      ).allMatches(body))
        _ngAttrs(m.group(0)!),
    ];
    // Numeric radio/number inputs grouped by name; the
    // vote group is the one whose values span a star
    // scale (0–5 or the half-star 0–10 of the site CSS).
    final Map<String, List<Map<String, String>>> groups = {};
    for (final Map<String, String> input in inputs) {
      final String name = input['name'] ?? '';
      final double? value = double.tryParse(input['value'] ?? '');
      if (name.isEmpty || value == null) continue;
      final String type = (input['type'] ?? '').toLowerCase();
      if (type != 'radio' && type != 'number' && type != 'range') continue;
      groups.putIfAbsent(name, () => []).add(input);
    }
    String? voteField;
    List<Map<String, String>>? voteInputs;
    for (final MapEntry<String, List<Map<String, String>>> group
        in groups.entries) {
      final List<double> values = [
        for (final Map<String, String> i in group.value)
          double.parse(i['value']!),
      ]..sort();
      final bool starScale =
          values.length >= 5 &&
          values.first >= 0 &&
          (values.last == 5 || values.last == 10);
      final bool named = RegExp(
        r'vote|rating|score|star',
        caseSensitive: false,
      ).hasMatch(group.key);
      if (starScale && (voteShaped || named)) {
        voteField = group.key;
        voteInputs = group.value;
        break;
      }
    }
    if (voteField == null || voteInputs == null) continue;
    final double maxValue = voteInputs
        .map((i) => double.parse(i['value']!))
        .reduce((a, b) => a > b ? a : b);
    final double divisor = maxValue == 10 ? 2 : 1;
    final Map<double, String> valuesByStars = {
      for (final Map<String, String> i in voteInputs)
        double.parse(i['value']!) / divisor: i['value']!,
    };
    double? currentStars;
    for (final Map<String, String> i in voteInputs) {
      if (i.containsKey('checked')) {
        currentStars = double.parse(i['value']!) / divisor;
      }
    }
    final Map<String, String> fields = {};
    for (final Map<String, String> input in inputs) {
      final String name = input['name'] ?? '';
      final String type = (input['type'] ?? '').toLowerCase();
      if (name.isEmpty || name == voteField) continue;
      // §975: submit every successful control the form
      // serves, not only hidden/checked — a text/select
      // default the vote endpoint expects was dropped.
      if (type == 'hidden' ||
          type == 'text' ||
          type == 'search' ||
          type == 'email' ||
          type == 'url' ||
          type == 'tel' ||
          type == '' ||
          ((type == 'checkbox' || type == 'radio') &&
              input.containsKey('checked'))) {
        fields[name] = input['value'] ?? '';
      }
    }
    for (final RegExpMatch m in RegExp(
      r'<textarea\b([^>]*)>(.*?)</textarea>',
      dotAll: true,
      caseSensitive: false,
    ).allMatches(body)) {
      final Map<String, String> a = _ngAttrs(m.group(1) ?? '');
      final String name = a['name'] ?? '';
      if (name.isNotEmpty && name != voteField) {
        fields[name] = newgroundsDecodeEntities(m.group(2) ?? '');
      }
    }
    for (final RegExpMatch m in RegExp(
      r'<select\b([^>]*)>(.*?)</select>',
      dotAll: true,
      caseSensitive: false,
    ).allMatches(body)) {
      final Map<String, String> a = _ngAttrs(m.group(1) ?? '');
      final String name = a['name'] ?? '';
      if (name.isEmpty || name == voteField) continue;
      String? chosen;
      String? first;
      for (final RegExpMatch o in RegExp(
        r'<option\b([^>]*)>',
        caseSensitive: false,
      ).allMatches(m.group(2) ?? '')) {
        final Map<String, String> oa = _ngAttrs(o.group(1) ?? '');
        first ??= oa['value'] ?? '';
        if (oa.containsKey('selected')) chosen = oa['value'] ?? '';
      }
      final String? value = chosen ?? first;
      if (value != null) fields[name] = value;
    }
    final Map<String, String> attrs = _ngAttrs(formAttrs);
    final String rawAction =
        attrs['action'] ?? attrs['data-action'] ?? attrs['data-url'] ?? '';
    final String action = rawAction.isEmpty
        ? pageUrl
        : Uri.parse(pageUrl).resolve(rawAction).toString();
    // §975 (419 on vote): the token may live only in the
    // page csrf-token meta (JS sends it as a header), not
    // as a hidden input inside the vote form.
    String? csrf =
        fields['_token'] ??
        fields['csrf_token'] ??
        fields['authenticity_token'];
    if (csrf == null || csrf.isEmpty) {
      for (final RegExpMatch m in RegExp(
        r'<meta\b[^>]*>',
        caseSensitive: false,
      ).allMatches(html)) {
        final Map<String, String> a = _ngAttrs(m.group(0)!);
        if ((a['name'] ?? '').toLowerCase() == 'csrf-token' &&
            (a['content'] ?? '').isNotEmpty) {
          csrf = a['content'];
          break;
        }
      }
    }
    return NewgroundsVoteForm(
      action: action,
      method: (attrs['method'] ?? 'post').toUpperCase(),
      fields: fields,
      voteField: voteField,
      valuesByStars: valuesByStars,
      currentStars: currentStars,
      csrfToken: (csrf == null || csrf.isEmpty) ? null : csrf,
    );
  }
  return null;
}

/// §1203 HAR (Okami 2026-12-30 13:01 CST, values
/// redacted): Add to Playlist opens
/// GET /playlists/entries/create?type=<n>&id=<id>
/// &isAjaxRequest=1; its script posts a new playlist
/// with the work to POST /playlists (form type,id,
/// title; 201 {id,title,url}), an existing one to
/// POST /playlists/<playlistId>/entries (form type,
/// id), and suggests existing playlists via
/// POST /playlists/suggest (form terms,q where q is
/// the opaque token the entries/create script serves;
/// never logged). Type/id are discovered from the
/// served entries/create link/script, never guessed
/// per kind (HAR proves art type=4 only).
class NewgroundsPlaylistTarget {
  const NewgroundsPlaylistTarget({required this.type, required this.id});
  final int type;
  final int id;
}

NewgroundsPlaylistTarget? newgroundsPlaylistTargetFromPageHtml(String html) {
  final RegExpMatch? link = RegExp(
    r'/playlists/entries/create\?[^"'
    "'"
    r'<> ]*type=(\d+)[^"'
    "'"
    r'<> ]*id=(\d+)',
  ).firstMatch(html);
  if (link != null) {
    return NewgroundsPlaylistTarget(
      type: int.parse(link.group(1)!),
      id: int.parse(link.group(2)!),
    );
  }
  final RegExpMatch? item = RegExp(
    r'"type"\s*:\s*(\d+)\s*,\s*"id"\s*:\s*(\d+)',
  ).firstMatch(html);
  if (item != null && html.contains('/playlists')) {
    return NewgroundsPlaylistTarget(
      type: int.parse(item.group(1)!),
      id: int.parse(item.group(2)!),
    );
  }
  return null;
}

/// The opaque suggest token the entries/create script
/// serves (SearchHelper data q). Never logged.
String? newgroundsPlaylistSuggestToken(String html) {
  final RegExpMatch? m = RegExp(
    r"name:\s*'q',\s*value:\s*"
    r'"([^"]+)"',
  ).firstMatch(html);
  return m?.group(1);
}

class NewgroundsPlaylistOption {
  const NewgroundsPlaylistOption({
    required this.id,
    required this.title,
    this.url,
  });
  final int id;
  final String title;
  final String? url;
}

/// Parse /playlists/suggest JSON defensively: HAR
/// proves {status:"success",data:null} for no match;
/// match rows carry label/value or title/id (+url)
/// per the entries/create template.
List<NewgroundsPlaylistOption> newgroundsPlaylistOptionsFromSuggest(
  Object? data,
) {
  Object? rows = data;
  if (data is Map) rows = data['data'] ?? data['results'] ?? data['items'];
  if (rows is! List) return const [];
  final List<NewgroundsPlaylistOption> out = [];
  for (final Object? row in rows) {
    if (row is! Map) continue;
    final int? id = int.tryParse(
      '${row['value'] ?? row['id'] ?? row['playlist_id'] ?? ''}',
    );
    final String title = '${row['label'] ?? row['title'] ?? ''}'.trim();
    if (id == null || id <= 0 || title.isEmpty) continue;
    out.add(
      NewgroundsPlaylistOption(
        id: id,
        title: title,
        url: row['url']?.toString(),
      ),
    );
  }
  return out;
}
