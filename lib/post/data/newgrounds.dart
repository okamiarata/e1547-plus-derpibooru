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
    posts.add(
      Post(
        id: link.hashCode.abs() % 900000000 + 100000000,
        file: image,
        sample: image,
        preview: image,
        width: 1000,
        height: 1000,
        ext: image == null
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
  final String? stem = image == null
      ? null
      : Uri.tryParse(image)?.pathSegments.lastOrNull;
  for (final RegExpMatch m in RegExp(
    r'https://art\.ngfiles\.com/(medium_views|images)/[^"\s]+',
  ).allMatches(unescaped)) {
    final String url = m.group(0)!;
    if (stem != null && !url.contains('/$stem')) continue;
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
    posts.add(
      Post(
        id: link.hashCode.abs() % 900000000 + 100000000,
        file: newgroundsTierUrls(image, window).file,
        sample: newgroundsTierUrls(image, window).preview,
        preview: newgroundsTierUrls(image, window).preview,
        width: imgWidth ?? 1000,
        height: imgHeight ?? 1000,
        // §874: a game card is web content (swf/HTML5),
        // never an image; movie/audio cards keep their
        // cover ext so the detail paints the cover and
        // the source link, with the section tag naming
        // the real kind (no player route was captured).
        ext: section == 'games'
            ? 'swf'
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
                section == 'podcasts')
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

  String url({required bool hot, required int page}) {
    final String path = hot ? hotPath : homePath;
    final String sort = hot ? 'views' : 'date';
    final String offset = page > 1
        ? '&offset=${(page - 1) * pageSize}&inner=1'
        : '';
    return 'https://www.newgrounds.com$path'
        '?$query&sort=$sort$offset';
  }
}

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
