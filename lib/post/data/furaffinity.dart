/// FurAffinity post and page parsing.
///
/// FurAffinity has no API: every read is an HTML page parsed back
/// into e1547 models. The selectors mirror the community clients
/// (see FURAFFINITY.md): faapi's `parse.py`, Ceylo's `FAPages`
/// (SwiftSoup), and ModdingFox's page classes (Jsoup) — all three
/// agree on the classic layout, and the selectors below were checked
/// against real captured pages (fixtures in
/// `test/post/data/fixtures/fa/`, from Ceylo's test suite).
///
/// Everything here is defensive: the site changes markup without
/// notice, and a page can come back as a Cloudflare challenge or a
/// system message instead of content. A figure that fails to parse
/// is skipped (the grid shows the rest); a submission page that
/// fails to parse throws a [FormatException] with a readable
/// message, which the UI shows as "Failed to load post".

import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('FurAffinity');

/// Canonical FurAffinity base for [host]: www, never the apex.
///
/// §1253 (Okami 2026-12-30 19:16 CST, PC build §1222–§1250:
/// «cada cierto tiempo me pide volver a iniciar sesión»): the
/// post client (§1223) and user client (§1252) already read
/// www directly, but the availability probe and account read
/// still asked the apex `/` — Dio drops Cookie on the apex->www
/// redirect, the probe parsed signed-out, and every probe
/// freshness window (5 min) re-offered sign-in over a live
/// session. Every leg reads the canonical host directly.
String furAffinityCanonicalBase(String host) {
  Uri uri = Uri.parse(host);
  if (uri.host.isEmpty && uri.path.isNotEmpty) uri = Uri.https(uri.path);
  final String name = uri.host.toLowerCase();
  if (name.isEmpty || name.startsWith('www.')) return uri.origin;
  return uri.replace(host: 'www.$name').origin;
}

/// Whether [post] is only a FurAffinity list figure, not the full
/// submission: list figures carry the thumbnail in sample/preview,
/// no file, zero size and the epoch date. A full submission always
/// has a file URL (image, story, audio or video download), so this
/// is the shared test detail/cache code uses to avoid presenting
/// the thumbnail partial as a completed detail.
bool isFurAffinityPartialPost(Post post) =>
    post.file == null &&
    post.size == 0 &&
    post.createdAt.millisecondsSinceEpoch == 0;

/// A FurAffinity gallery/scraps folder, treated in the app as a
/// synthetic pool (Okami, 2026-12-09): the folder page lists its
/// submissions newest first, so the pool reader reverses them
/// into chapter order.
class FurAffinityFolder {
  const FurAffinityFolder({
    required this.id,
    required this.username,
    required this.title,
    required this.url,
    this.count,
    this.description = '',
  });

  final int id;
  final String username;
  final String title;
  final String url;
  final int? count;
  final String description;

  String get poolKey => 'fa-folder:$username:$id';

  FurAffinityFolder copyWith({
    String? title,
    int? count,
    String? description,
  }) => FurAffinityFolder(
    id: id,
    username: username,
    title: title ?? this.title,
    url: url,
    count: count ?? this.count,
    description: description ?? this.description,
  );
}

final RegExp _furAffinityFolderPattern = RegExp(
  r'/(?:gallery|scraps)/([^/]+)/folder/(\d+)(?:/([^/?#]+))?',
);

String _furAffinityFolderTitle(String? text, String? slug) {
  String title = (text ?? '')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      // The my-folders page labels links "Animalidad (Folder)"
      // (HAR 2026-12-11); the suffix is chrome, not the title.
      .replaceAll(RegExp(r'\s*\(Folder\)$'), '');
  final String slugTitle = (slug ?? '')
      .replaceAll(RegExp(r'[-_]+'), ' ')
      .trim();
  // Submission pages label the link by category, e.g.
  // "Writing - The Season of Two Fleets"; the folder's own
  // title is the part matching its slug.
  final int split = title.indexOf(' - ');
  if (split > 0 && slugTitle.isNotEmpty) {
    final String rest = title.substring(split + 3).trim();
    String normalize(String value) =>
        value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    if (normalize(rest) == normalize(slugTitle)) title = rest;
  }
  if (title.isNotEmpty) return title;
  if (slugTitle.isEmpty) return 'FurAffinity folder';
  return slugTitle
      .split(' ')
      .map(
        (word) => word.isEmpty
            ? word
            : '${word[0].toUpperCase()}${word.substring(1)}',
      )
      .join(' ');
}

/// Parses a FurAffinity folder URL, or null when [url] is not one.
FurAffinityFolder? parseFurAffinityFolderUrl(
  String url, {
  String? title,
  int? count,
  String baseUrl = 'https://www.furaffinity.net',
}) {
  final RegExpMatch? match = _furAffinityFolderPattern.firstMatch(url);
  if (match == null) return null;
  final String username = Uri.decodeComponent(match.group(1)!);
  final int? id = int.tryParse(match.group(2)!);
  if (id == null || username.isEmpty) return null;
  final String? slug = match.group(3);
  final String path =
      '/gallery/$username/folder/$id${slug == null ? '' : '/$slug'}/';
  return FurAffinityFolder(
    id: id,
    username: username,
    title: _furAffinityFolderTitle(title, slug),
    url: '$baseUrl$path',
    count: count,
  );
}

/// Every folder linked from [doc] (a submission's Folders
/// section, or a gallery's folder list with submission counts
/// in the link titles), deduped by folder id.
List<FurAffinityFolder> furAffinityFoldersFromDocument(
  Document doc, {
  required String baseUrl,
}) {
  final Map<String, FurAffinityFolder> folders = {};
  for (final Element link in doc.querySelectorAll('a[href*="/folder/"]')) {
    final String href = link.attributes['href'] ?? '';
    final int? count = int.tryParse(
      RegExp(
            r'(\d+)\s+submissions?',
          ).firstMatch(link.attributes['title'] ?? '')?.group(1) ??
          '',
    );
    final FurAffinityFolder? folder = parseFurAffinityFolderUrl(
      href,
      title: link.text,
      count: count,
      baseUrl: baseUrl,
    );
    if (folder != null) {
      folders.putIfAbsent(folder.poolKey, () => folder);
    }
  }
  return folders.values.toList();
}

final Map<int, List<FurAffinityFolder>> _furAffinityFoldersByPost = {};

/// Folders a fetched submission belongs to, recorded when its
/// page was parsed (the Post model has no folder field, and
/// overloading `pools` would collide with parent-chain roots).
List<FurAffinityFolder> furAffinityFoldersForPost(int postId) =>
    _furAffinityFoldersByPost[postId] ?? const [];

/// Records [folders] for [postId] (submission parser; tests).
void registerFurAffinityFoldersForPost(
  int postId,
  List<FurAffinityFolder> folders,
) {
  _furAffinityFoldersByPost[postId] = folders;
}

/// One parsed FurAffinity list item, or `null` when the figure
/// cannot be parsed (a malformed figure must not break the grid).
Post? furAffinityPostFromFigure(Element figure) {
  try {
    final String idAttr = figure.attributes['id'] ?? '';
    if (!idAttr.startsWith('sid-')) return null;
    final int? id = int.tryParse(idAttr.substring(4));
    if (id == null) return null;

    final Element? img =
        figure.querySelector('b u a img') ?? figure.querySelector('img');
    String? thumbSrc = img?.attributes['src'];
    if (thumbSrc == null || thumbSrc.isEmpty || thumbSrc.startsWith('data:')) {
      thumbSrc = img?.attributes['data-src'];
    }
    if (thumbSrc == null || thumbSrc.isEmpty) {
      thumbSrc = img?.attributes['srcset']
          ?.split(',')
          .first
          .trim()
          .split(RegExp(r'\s+'))
          .first;
    }
    if (thumbSrc == null || thumbSrc.isEmpty) return null;
    final String thumb = thumbSrc.startsWith('//')
        ? 'https:$thumbSrc'
        : thumbSrc.startsWith('/')
        ? 'https://www.furaffinity.net$thumbSrc'
        : thumbSrc;
    final int width = int.tryParse(img?.attributes['data-width'] ?? '') ?? 400;
    final int height =
        int.tryParse(img?.attributes['data-height'] ?? '') ?? 400;

    final List<Element> caption = figure.querySelectorAll('figcaption p a');
    if (caption.length < 2) return null;
    final String title = caption[0].text.trim();
    final String authorHref = caption[1].attributes['href'] ?? '';
    final RegExpMatch? authorMatch = RegExp(
      r'/user/(.+)/',
    ).firstMatch(authorHref);
    if (authorMatch == null) return null;
    final String author = authorMatch.group(1) ?? '';
    if (author.isEmpty) return null;

    final String ratingValue =
        furAffinityRating(figure.attributes['class']) ?? 's';
    // Figure type class: t-text/t-story writing reads as a
    // book, t-video as video (play badge), t-audio/t-music as
    // music, t-flash as web; the thumbnail stays as cover.
    // Match whole class tokens only: figures also carry
    // `u-<username>`, and a substring test turned usernames
    // containing e.g. `t-video` into video posts. Image
    // figures keep the thumbnail URL's real image extension
    // (notably GIF) instead of a blanket JPG.
    final Set<String> figureClasses = figure.classes.toSet();
    final String thumbExt = _extensionOf(thumb);
    const Set<String> imageExts = {
      'jpg',
      'jpeg',
      'png',
      'gif',
      'webp',
      'bmp',
      'avif',
    };
    // An explicit image/photo figure is never reclassified
    // as music/video/text/flash by another token or by the
    // search chip that returned it (phone evidence
    // 2026-12-10: images under Music with a music badge).
    final String ext =
        figureClasses.contains('t-image') || figureClasses.contains('t-photo')
        ? (imageExts.contains(thumbExt) ? thumbExt : 'jpg')
        : figureClasses.any(
            const {'t-text', 't-story', 't-poetry', 't-writing'}.contains,
          )
        ? 'txt'
        : figureClasses.contains('t-video')
        ? 'mp4'
        : figureClasses.contains('t-audio') || figureClasses.contains('t-music')
        ? 'mp3'
        : figureClasses.contains('t-flash')
        ? 'swf'
        : imageExts.contains(thumbExt)
        ? thumbExt
        : 'jpg';
    registerAuthorAvatar(
      host: 'furaffinity.net',
      username: author,
      avatarUrl: furAffinityAvatarUrl(author),
    );
    return Post(
      id: id,
      // A list figure carries no full file URL and no dimensions of
      // its own: the thumb stands in for file/sample/preview, and
      // the thumb's own dimensions keep the aspect ratio real (the
      // grid computes `width / height`, and 0/0 would be NaN).
      file: null,
      sample: thumb,
      preview: thumb,
      width: width,
      height: height,
      ext: ext,
      size: 0,
      variants: null,
      // Tags are not on the figure: the detail fetch fills them.
      tags: const {'general': []},
      // The figure carries no numeric uploader id (FurAffinity user
      // ids are UUIDs, not ints): the author name is the identity.
      uploaderId: 0,
      uploaderName: author,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: null,
      // No score and no counts on a figure: favorites is the score
      // surrogate, and it is only known on the submission page.
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.values.byName(ratingValue),
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: title,
      sources: ['https://www.furaffinity.net/view/$id/'],
      pools: const [],
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable FurAffinity figure', {'error': e});
    return null;
  }
}

/// A parsed FurAffinity list page (search results, a gallery, a
/// favorites page, scraps, or the watched-submissions feed):
/// the posts on it, and the URL of the next page when the page
/// links one (galleries, favorites and scraps paginate by URL, not
/// by page number — the "Next" form's action carries a server-side
/// id token; the feed links `/msg/submissions/new~<sid>@72`).
///
/// Search pages have no next URL here: they paginate with the
/// `page` query parameter, which the caller passes.
///
/// Search figures are scoped to `section#gallery-search-results`
/// and Recent Submissions (Browse) figures to
/// `section#gallery-browse` when the page has one (Ceylo's
/// `FASearchPage`, June 2026): those pages can carry other figures
/// outside the results, and only the ones inside the section are
/// results. Other list pages have no such section and fall back to
/// every `sid-` figure.
List<Element> _furAffinityListFigures(Document doc) {
  List<Element> scoped = doc.querySelectorAll(
    'section#gallery-search-results figure',
  );
  if (scoped.isEmpty) {
    scoped = doc.querySelectorAll('section#gallery-browse figure');
  }
  return scoped.isNotEmpty
      ? scoped
      : doc.querySelectorAll('figure[id^="sid-"]');
}

/// How many submission figures a list page carries, before parsing.
/// A page with figures but no parsed posts is a parser failure, not
/// an empty result, and callers must not present it as "No posts".
int furAffinityListFigureCount(Document doc) =>
    _furAffinityListFigures(doc).length;

({List<Post> posts, String? nextUrl}) furAffinityListPage(
  Document doc, {
  required String baseUrl,
}) {
  final List<Element> figures = _furAffinityListFigures(doc);
  final Set<int> seenIds = {};
  final List<Post> posts = figures
      .map(furAffinityPostFromFigure)
      .whereType<Post>()
      .where((post) => seenIds.add(post.id))
      .toList();

  String? nextUrl;
  // Galleries, favorites and scraps: a "Next" form whose action is
  // the next page's URL (`/favorites/<user>/<fav_id>/next`).
  for (final Element form in doc.querySelectorAll(
    'div.gallery-navigation form',
  )) {
    if (form.text.trim() == 'Next') {
      final String? action = form.attributes['action'];
      if (action != null && action.isNotEmpty) {
        nextUrl = action.startsWith('http') ? action : '$baseUrl$action';
      }
      break;
    }
  }
  // Watched-submissions feed: a "Next 72" link to the next sid
  // window (`/msg/submissions/new~<sid>@72`). The link is picked
  // by its text, not by its href: the page also links the
  // *previous* window (`/msg/submissions/new~<sid>@72` with the
  // text "Prev. 72"), and taking the first such href sent the
  // pager backwards — page 3 re-fetched page 1's window, so the
  // feed cycled 1 → 2 → 1 → 2 and never advanced (Ceylo reads
  // the Prev/Next `<a>` buttons the same way).
  if (nextUrl == null) {
    for (final Element link in doc.querySelectorAll(
      'a[href*="/msg/submissions/new~"]',
    )) {
      if (link.text.trim().startsWith('Next')) {
        final String? href = link.attributes['href'];
        if (href != null && href.isNotEmpty) {
          nextUrl = href.startsWith('http') ? href : '$baseUrl$href';
        }
        break;
      }
    }
  }
  return (posts: posts, nextUrl: nextUrl);
}

/// What Ceylo's `FASearchPage` reads off a `/search/` page besides
/// the results: whether the site fell back to recent uploads
/// (`#search-results.query-not-provided` — the query was empty
/// after translation, so these are not search results), and the
/// ratings the account is allowed to search (FA renders the
/// sidebar rating checkboxes `disabled` for the ones it restricts,
/// e.g. General-only accounts can't toggle Mature/Adult).
({bool displayingRecentUploads, Set<Rating> allowedRatings})
furAffinitySearchPageInfo(Document doc) {
  final Element? results = doc.querySelector('#search-results');
  final bool displayingRecentUploads =
      results?.classes.contains('query-not-provided') ?? false;
  final List<Element> ratingInputs = doc.querySelectorAll(
    'input[name^="rating-"]',
  );
  if (ratingInputs.isEmpty) {
    // Defensive: no rating inputs found → stay optimistic.
    return (
      displayingRecentUploads: displayingRecentUploads,
      allowedRatings: {...Rating.values},
    );
  }
  final Set<Rating> allowed = {};
  for (final Element input in ratingInputs) {
    if (input.attributes.containsKey('disabled')) continue;
    // The checkbox name is `rating-general` / `rating-mature` /
    // `rating-adult` (Ceylo's `Rating(searchParamName:)`).
    switch (input.attributes['name']) {
      case 'rating-general':
        allowed.add(Rating.s);
      case 'rating-mature':
        allowed.add(Rating.q);
      case 'rating-adult':
        allowed.add(Rating.e);
    }
  }
  return (
    displayingRecentUploads: displayingRecentUploads,
    allowedRatings: allowed,
  );
}

/// A parsed FurAffinity submission page (`/view/:id`): the post,
/// the fav-toggle link scraped from the page, and whether the
/// submission is currently faved.
///
/// The fav link is the `+Fav`/`-Fav` button (`#submission-options`
/// first, the older `div.favorite-nav` as fallback); its href is
/// `/fav/:id/?key=...` or `/unfav/:id/?key=...`, and the key is
/// what makes the toggle work — it only exists on this page.
({Post post, String favUrl, bool isFavorited}) furAffinitySubmissionPage(
  Document doc, {
  required int id,
  required String baseUrl,
}) {
  final Element? img =
      doc.querySelector('img#submissionImg') ??
      doc.querySelector('img[data-fullview-src]') ??
      doc.querySelector('.submission-area img');
  final Element? video = doc.querySelector('.submission-area video');
  final Element? embed = doc.querySelector(
    '.submission-area iframe, .submission-area embed, '
    '.submission-area object',
  );
  String? meta(String property) => doc
      .querySelector('meta[property="$property"], meta[name="$property"]')
      ?.attributes['content'];
  final String? previewSrc =
      img?.attributes['data-preview-src'] ??
      video?.attributes['poster'] ??
      meta('og:image') ??
      meta('twitter:image');
  final String? fullviewSrc = img?.attributes['data-fullview-src'];
  String? absolutize(String? value) {
    if (value == null || value.isEmpty) return null;
    if (value.startsWith('//')) return 'https:$value';
    if (value.startsWith('/')) return '$baseUrl$value';
    return value;
  }

  final String? preview = absolutize(previewSrc);
  final String? videoSrc = absolutize(
    video?.attributes['src'] ??
        video?.querySelector('source')?.attributes['src'] ??
        meta('og:video:secure_url') ??
        meta('og:video:url') ??
        meta('og:video') ??
        meta('twitter:player:stream'),
  );
  // Embedded video submissions (FA, Oct 2026) may carry no
  // downloadable file at all: the embed is the submission.
  // Store the canonical watch page, not the embed URL: Open
  // launches the file externally and a directly opened
  // YouTube embed answers Error 153 (phone evidence
  // 2026-12-09).
  final String? embedRaw = absolutize(
    embed?.attributes['src'] ?? embed?.attributes['data'],
  );
  final String? embedSrc = embedRaw == null
      ? null
      : canonicalExternalVideoUrl(embedRaw);

  String? downloadHref;
  for (final Element link in doc.querySelectorAll('a')) {
    final String href = link.attributes['href'] ?? '';
    // The Download button's label is not stable (icon +
    // text, localization); its d.furaffinity.net target is.
    if (link.text.trim() == 'Download' ||
        href.contains('d.furaffinity.net/') ||
        href.contains('/download/')) {
      downloadHref = href;
      break;
    }
  }
  String? downloadUrl;
  if (downloadHref != null && downloadHref.isNotEmpty) {
    downloadUrl = downloadHref.startsWith('//')
        ? 'https:$downloadHref'
        : downloadHref.startsWith('/')
        ? '$baseUrl$downloadHref'
        : downloadHref;
  }

  // The page's own content-type class is the strongest type
  // evidence (`page-content-type-image|music|text|...` in
  // the captured fixtures): an image page stays image even
  // with an unrelated iframe/download, and a music page
  // stays music even though its cover is an image.
  final Set<String> pageClasses =
      doc.querySelector('#submission_page')?.classes.toSet() ?? const {};
  final String? pageContentType = switch (pageClasses) {
    _ when pageClasses.contains('page-content-type-image') => 'image',
    _ when pageClasses.contains('page-content-type-music') => 'music',
    _ when pageClasses.contains('page-content-type-text') => 'text',
    _ when pageClasses.contains('page-content-type-video') => 'video',
    _ when pageClasses.contains('page-content-type-flash') => 'flash',
    // HAR 2026-12-11 open-video: embedded-video submissions
    // are page-content-type-embed with no download at all;
    // unrecognized, they threw "no file URL".
    _ when pageClasses.contains('page-content-type-embed') => 'embed',
    _ => null,
  };
  final bool isImage = pageContentType == 'image';
  final bool isText =
      pageContentType == 'text' ||
      (pageContentType == null &&
          doc.querySelector('div.submission-area.submission-writing') != null);
  final bool isAudio =
      pageContentType == 'music' ||
      (pageContentType == null &&
          doc.querySelector('div.submission-area.submission-music') != null);
  final bool isFlash =
      pageContentType == 'flash' ||
      (pageContentType == null &&
          doc.querySelector('div.submission-area.submission-flash') != null);
  const Set<String> directVideoExts = {
    'mp4',
    'webm',
    'mov',
    'mkv',
    'avi',
    'm3u8',
  };
  final bool directDownload =
      downloadUrl != null &&
      directVideoExts.contains(_extensionOf(downloadUrl));
  final String? embedHost = embedSrc == null
      ? null
      : Uri.tryParse(embedSrc)?.host.toLowerCase();
  final bool knownVideoEmbed =
      embedSrc != null &&
      (embedSrc != embedRaw ||
          const {
            'youtube.com',
            'www.youtube.com',
            'm.youtube.com',
            'music.youtube.com',
            'youtube-nocookie.com',
            'www.youtube-nocookie.com',
            'vimeo.com',
            'www.vimeo.com',
            'player.vimeo.com',
          }.contains(embedHost));
  // An arbitrary iframe/object in the submission area is not
  // proof of a video submission: image pages can carry one,
  // and classifying by its mere presence turned images into
  // videos. The submission-video area, a real <video>/og:video
  // source, a direct-video download, or a known video embed
  // are the evidence.
  final bool isVideo =
      pageContentType == 'video' ||
      pageContentType == 'embed' ||
      (pageContentType == null &&
          (doc.querySelector('div.submission-area.submission-video') != null ||
              video != null ||
              videoSrc != null ||
              directDownload ||
              knownVideoEmbed));

  String? file;
  String? fullview;
  if (fullviewSrc != null && fullviewSrc.isNotEmpty) {
    fullview = fullviewSrc.startsWith('//')
        ? 'https:$fullviewSrc'
        : fullviewSrc;
  }
  const Set<String> imageExts = {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'bmp',
    'avif',
  };
  if (isText || isAudio || isFlash) {
    // Stories, music and flash are document-backed: the file
    // is the download, the rendered page thumbnail (stories)
    // or cover (music) is the preview. Music plays in the
    // audio viewer (PostType.audio) with that cover.
    file = downloadUrl;
  } else if (isImage) {
    // An image page's file is its image, never an unrelated
    // audio/video download or embed found on the page.
    file =
        fullview ??
        (downloadUrl != null && imageExts.contains(_extensionOf(downloadUrl))
            ? downloadUrl
            : preview);
  } else if (isVideo) {
    // Video submissions may have no `#submissionImg` fullview.
    // Prefer a direct-video download/source; an embed-only
    // submission keeps its canonical watch page. A JPG/GIF
    // download on a video page is only a cover, never the
    // playable file.
    file = directDownload ? downloadUrl : videoSrc ?? embedSrc ?? downloadUrl;
  } else {
    file = fullview ?? downloadUrl;
  }
  file ??= downloadUrl;
  if (file == null || file.isEmpty) {
    throw const FormatException(
      'FurAffinity: submission page has no file URL.',
    );
  }
  String ext = isText ? 'txt' : _extensionOf(file);
  if (isImage && !imageExts.contains(ext)) {
    ext = 'jpg';
  } else if (isAudio &&
      !const {
        'mp3',
        'wav',
        'ogg',
        'oga',
        'flac',
        'm4a',
        'aac',
        'opus',
      }.contains(ext)) {
    ext = 'mp3';
  } else if (isFlash && ext != 'swf') {
    ext = 'html';
  }
  final bool directVideo = directVideoExts.contains(ext);
  if (isVideo && !directVideo) {
    // A direct FA file with an odd extension still plays;
    // an external embed (YouTube/Vimeo/...) is web content
    // with cover + Open, never a fake mp4 the player
    // chokes on (phone evidence 2026-12-09).
    ext = file == embedSrc ? 'html' : 'mp4';
  }

  final Element? artistNode = doc.querySelector(
    '.submission-description-artist',
  );
  final Element? authorLink = artistNode?.querySelector('a[href^="/user/"]');
  final String authorHref = authorLink?.attributes['href'] ?? '';
  final String author =
      RegExp(r'/user/(.+)/').firstMatch(authorHref)?.group(1) ?? '';

  registerAuthorAvatar(
    host: 'furaffinity.net',
    username: author,
    avatarUrl: author.isEmpty ? null : furAffinityAvatarUrl(author),
  );
  final Element? dateNode = doc.querySelector(
    '.submission-description-header span.popup_date',
  );
  DateTime? createdAt;
  final String? dataTime = dateNode?.attributes['data-time'];
  if (dataTime != null) {
    final int? seconds = int.tryParse(dataTime);
    if (seconds != null) {
      createdAt = DateTime.fromMillisecondsSinceEpoch(
        seconds * 1000,
        isUtc: true,
      );
    }
  }
  createdAt ??= furAffinityParseDate(dateNode?.attributes['title']);
  createdAt ??= DateTime.fromMillisecondsSinceEpoch(0);

  int stat(String title) {
    final Element? node = doc.querySelector(
      '.submission-page-stats > div[title="$title"] > div',
    );
    if (node == null) return 0;
    final String digits = node.text.replaceAll(RegExp(r'[^0-9]'), '');
    return int.tryParse(digits) ?? 0;
  }

  final int commentCount = stat('Comments');
  final int favCount = stat('Favorites');
  final String ratingText =
      doc
          .querySelector('.submission-page-stats div[class*="c-contentRating"]')
          ?.text
          .trim() ??
      '';
  final String ratingValue = furAffinityRating(ratingText) ?? 's';

  final Map<String, String> contentStats = _contentStats(doc);
  int width = 0;
  int height = 0;
  final RegExpMatch? resolution = RegExp(
    r'(\d+)\s*x\s*(\d+)',
  ).firstMatch(contentStats['Resolution'] ?? '');
  if (resolution != null) {
    width = int.tryParse(resolution.group(1)!) ?? 0;
    height = int.tryParse(resolution.group(2)!) ?? 0;
  }
  // A video or document without a Resolution row keeps the
  // preview's dimensions: 0/0 would make the aspect ratio NaN.
  if (width <= 0 || height <= 0) {
    width = 400;
    height = 400;
  }
  final int size = furAffinityFileSize(contentStats['File Size']) ?? 0;

  final List<String> keywords = _submissionTags(doc);

  Element? favLink;
  for (final Element link in doc.querySelectorAll('a')) {
    final String text = link.text.trim();
    final String href = link.attributes['href'] ?? '';
    if ((text == '+Fav' && href.contains('/fav/')) ||
        (text == '-Fav' && href.contains('/unfav/'))) {
      favLink = link;
      break;
    }
  }
  favLink ??= doc.querySelector('div.favorite-nav a.button.standard');
  if (favLink == null) {
    throw const FormatException(
      'FurAffinity: submission page has no fav button (signed out?).',
    );
  }
  final String favHref = favLink.attributes['href'] ?? '';
  if (favHref.isEmpty) {
    throw const FormatException('FurAffinity: fav button has no link.');
  }
  final String favUrl = favHref.startsWith('http')
      ? favHref
      : '$baseUrl$favHref';
  final bool isFavorited =
      favLink.text.trim() == '-Fav' || favHref.contains('/unfav/');

  final Element? descriptionNode = doc.querySelector(
    '.submission-description-text',
  );
  descriptionNode?.querySelector('div.submission-footer')?.remove();
  final String description = descriptionNode?.text.trim() ?? '';
  int? prevId;
  int? nextId;
  int? firstId;
  bool navSequence = false;
  // HAR 2026-12-11 first-next-prev: the site renders the
  // author's nav as span.parsed_nav_links with
  // "<<< PREV | FIRST | NEXT >>>", and on the first page
  // PREV/FIRST link to the submission itself. A self link
  // still proves the sequence (pool root = this post); it
  // just is not a parent. Scan the nav span first, then the
  // whole description for hand-written prev/next links.
  final List<Element> navLinks = [
    ...doc.querySelectorAll('.parsed_nav_links a[href]'),
    ...descriptionNode?.querySelectorAll('a[href]') ?? const <Element>[],
  ];
  for (final Element a in navLinks) {
    final String href = a.attributes['href'] ?? '';
    final int? linked = int.tryParse(
      RegExp(r'/view/(\d+)').firstMatch(href)?.group(1) ?? '',
    );
    if (linked == null) continue;
    final String label = a.text.trim().toLowerCase();
    if (label.contains('prev') || label.contains('previous')) {
      navSequence = true;
      if (linked != id) prevId ??= linked;
    } else if (label.contains('next')) {
      navSequence = true;
      if (linked != id) nextId ??= linked;
    } else if (label.contains('first') || label.contains('start')) {
      navSequence = true;
      firstId ??= linked;
    }
  }
  final int poolRoot = firstId ?? prevId ?? id;
  final bool inSequence =
      navSequence || prevId != null || nextId != null || firstId != null;

  registerFurAffinityFoldersForPost(
    id,
    furAffinityFoldersFromDocument(doc, baseUrl: baseUrl),
  );

  // Writing/music/video/flash without a served cover: the
  // author's profile image stands in, never the document,
  // audio, video or flash file rendered as a broken image.
  final String? cover =
      preview ??
      (fullview != null && imageExts.contains(_extensionOf(fullview))
          ? fullview
          : null) ??
      (isText || isAudio || isVideo || isFlash || ext == 'swf'
          ? (author.isEmpty ? null : furAffinityAvatarUrl(author))
          : file);
  return (
    post: Post(
      id: id,
      file: file,
      sample: cover,
      preview: cover,
      width: width,
      height: height,
      ext: ext,
      size: size,
      variants: null,
      // FurAffinity tags have no namespaces: every keyword is
      // flat, and the submission's author is the artist, not a tag.
      tags: {'general': keywords},
      uploaderId: 0,
      uploaderName: author.isEmpty ? null : author,
      createdAt: createdAt,
      updatedAt: null,
      // No score on FurAffinity: the favorites count stands in.
      score: favCount,
      vote: null,
      isDeleted: false,
      rating: Rating.values.byName(ratingValue),
      favCount: favCount,
      isFavorited: isFavorited,
      commentCount: commentCount,
      description: description,
      sources: ['$baseUrl/view/$id/'],
      pools: inSequence ? [poolRoot] : const [],
      relationships: Relationships(
        parentId: prevId,
        hasChildren: nextId != null,
        hasActiveChildren: nextId != null ? true : null,
        children: [if (nextId != null) nextId],
      ),
    ),
    favUrl: favUrl,
    isFavorited: isFavorited,
  );
}

/// The `submission-content-stats` table as a label -> value map
/// (`Category`, `Theme`, `Species`, `Resolution`, `File Size`).
/// Text submissions omit some rows, so callers must tolerate
/// misses.
Map<String, String> _contentStats(Document doc) {
  final Element? table = doc.querySelector('.submission-content-stats');
  if (table == null) return const {};
  final List<Element> spans = table.children
      .where((e) => e.localName == 'span')
      .toList();
  if (spans.length < 2) return const {};
  final List<String> labels = spans[0].children
      .where((e) => e.localName == 'span')
      .map((e) => e.text.trim())
      .toList();
  final List<String> values = spans[1].children
      .where((e) => e.localName == 'span')
      .map((e) => e.text.trim())
      .toList();
  if (labels.isEmpty || labels.length != values.length) return const {};
  return {for (int i = 0; i < labels.length; i++) labels[i]: values[i]};
}

/// Keywords (tags) of a FurAffinity submission page, parsed from its
/// raw HTML without needing the rest of the page (no fav button or
/// stats required — used by the character gallery's tag sync, which
/// only needs the keywords of a linked publication).
List<String> furAffinitySubmissionTagsFromHtml(String html) =>
    _submissionTags(parse(html));

/// The submission's keywords (tags).
///
/// Each tag is a wrapper span holding an (empty) `.tag-block`
/// anchor whose `data-tag-name` is the name. A legacy-format tag
/// additionally renders its name as a `.tag-invalid` span next to
/// the anchor — the same tag, not a second one, so names are
/// de-duplicated in order. When a wrapper has no usable anchor,
/// the invalid span's text is the name.
List<String> _submissionTags(Document doc) {
  final List<Element> containers = doc.querySelectorAll(
    '.submission-tags span.tags',
  );
  final List<Element> effective = containers.isNotEmpty
      ? containers
      : doc.querySelectorAll('section.tags-row span.tags');
  final List<String> tags = [];
  final Set<String> seen = {};
  void add(String? name) {
    final String trimmed = name?.trim() ?? '';
    if (trimmed.isNotEmpty && seen.add(trimmed)) tags.add(trimmed);
  }

  for (final Element container in effective) {
    final Iterable<Element> wrappers = container.children.where(
      (e) => e.localName == 'span',
    );
    if (wrappers.isNotEmpty) {
      for (final Element wrapper in wrappers) {
        add(wrapper.querySelector('.tag-block')?.attributes['data-tag-name']);
        add(wrapper.querySelector('.tag-invalid')?.text);
      }
    } else {
      // Older layout without wrapper spans: take any tag names
      // found inside the container directly.
      for (final Element el in container.querySelectorAll(
        '.tag-block, .tag-invalid',
      )) {
        add(el.attributes['data-tag-name'] ?? el.text);
      }
    }
  }
  return tags;
}

String _extensionOf(String url) {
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

/// The user a page was served to, as named by the mobile navigation
/// every logged-in FurAffinity page carries. `null` when the page
/// was served logged out.
///
/// Three selectors, in order — one markup change must not
/// false-report "session expired" (audit §2.2):
/// 1. the mobile navigation's user heading (the original);
/// 2. the logged-in user's avatar (`img.loggedin_user_avatar`,
///    the selector FAAPI and FAFeed both use for login state):
///    its enclosing link is `/user/<name>/` and its alt text is
///    the display name;
/// 3. the same mobile-nav heading with less nesting, for a
///    restructure of the accordion wrappers around it.
({String username, String displayUsername})? furAffinityLoggedInUser(
  Document doc,
) {
  final Element? link = doc.querySelector(
    'body div.mobile-navigation div.nav-ac-container '
    'article.nav-ac-content div.mobile-nav-content-container '
    'div.aligncenter h2 a',
  );
  final ({String username, String displayUsername})? fromNav = _faUserLink(
    link,
  );
  if (fromNav != null) return fromNav;
  final Element? avatar = doc.querySelector('img.loggedin_user_avatar');
  if (avatar != null) {
    Element? node = avatar.parent;
    while (node != null && node.localName != 'a') {
      node = node.parent;
    }
    // §1167: desktop top-nav avatar can carry an empty alt;
    // the loggedin class itself only renders signed in, so
    // fall back to the username from its /user/ link.
    final String? alt = avatar.attributes['alt'];
    final ({String username, String displayUsername})? fromAvatar = _faUserLink(
      node,
      displayName: (alt == null || alt.trim().isEmpty)
          ? RegExp(
              r'/user/([^/]+)/?',
            ).firstMatch(node?.attributes['href'] ?? '')?.group(1)
          : alt,
    );
    if (fromAvatar != null) return fromAvatar;
  }
  final Element? looseLink = doc.querySelector(
    'div.mobile-navigation div.aligncenter h2 a',
  );
  final ({String username, String displayUsername})? fromLoose = _faUserLink(
    looseLink,
  );
  if (fromLoose != null) return fromLoose;
  // §1157 (Okami 2026-12-29 13:44 CST, PC build §1150–§1156:
  // «Acabo de iniciar sesión en furaffinity y da error» — feed
  // said session expired right after sign-in): §1155 taught the
  // capture proof the desktop profile marks, but the feed parse
  // still only read mobile navigation/avatar, so a desktop page
  // served signed-in read as signed out. Desktop marks: Edit
  // Profile (/controls/) or a logout link, vetoed by Log In;
  // the username comes from a /user/ link on the same page.
  bool desktopMark = false;
  bool logIn = false;
  ({String username, String displayUsername})? userLink;
  for (final Element link in doc.querySelectorAll('a')) {
    final String href = (link.attributes['href'] ?? '').toLowerCase();
    final String text = link.text.trim().toLowerCase();
    if (href.contains('/controls/') || href.contains('/logout')) {
      desktopMark = true;
    }
    if (text == 'log in' || href.contains('/login')) logIn = true;
    userLink ??= _faUserLink(link);
  }
  // §1190 log amendment (2026-12-30): capture proof
  // (§1167) already accepts strong signed nav over a
  // Log In body, but this feed parse still vetoed it —
  // SessionDetect said ready/pageProof=true while Dio
  // and hidden reads parsed signed-out. Controls/logout
  // only render signed in; a guest login page has
  // neither, so strong nav wins over the Log In link.
  if (desktopMark) return userLink;
  if (logIn) return null;
  return null;
}

/// Parses a `/user/<name>/` link into the (username, display name)
/// pair, or null when [link] is null or not a user link.
/// [displayName] overrides the link text (the avatar's alt text).
({String username, String displayUsername})? _faUserLink(
  Element? link, {
  String? displayName,
}) {
  if (link == null) return null;
  final String href = link.attributes['href'] ?? '';
  final String? username = RegExp(
    r'/user/([^/]+)/?',
  ).firstMatch(href)?.group(1);
  if (username == null || username.isEmpty) return null;
  final String display = (displayName ?? link.text).trim();
  if (display.isEmpty) return null;
  return (username: username, displayUsername: display);
}

/// Whether the HTML of a FurAffinity page proves the user is signed
/// in: the page is not a Cloudflare challenge page and it names the
/// logged-in user (see [furAffinityLoggedInUser]).
///
/// Cookie presence alone proves nothing about the page that just
/// loaded: the sign-in WebView's jar still holds the old session
/// cookies on purpose (see `clearCloudflareCookiesForHost` in
/// `lib/account/widget/cookie.dart`), so a gate on `a` + `b` fires
/// on the login form and on the challenge page itself — saving the
/// stale session and closing the sign-in before the user can type
/// a password or Cloudflare can finish. Only the page naming the
/// user proves a fresh login, on any landing path (`/`, `/user/*`,
/// `/msg/submissions/`, `/controls/`, ...).
bool furAffinityCapturePageProvesLogin(String html) {
  if (isFurAffinityChallengeHtml(html)) return false;
  final Document doc = furAffinityParseHtml(html);
  if (furAffinityLoggedInUser(doc) != null) return true;
  // §1155 (Okami 2026-12-29 13:10 CST, PC): the desktop
  // profile page names the account and shows Edit Profile,
  // but carries neither the mobile navigation nor
  // img.loggedin_user_avatar the proof above reads, so
  // Confirm stayed opaque over a real signed-in page and
  // nothing ever saved — leaving and retrying showed the
  // login form again. Edit Profile (/controls/) only
  // renders on your own profile; a guest viewing someone
  // else's profile never sees it, and the Log In link
  // vetoes any stale markup.
  bool editProfile = false;
  bool logIn = false;
  bool strongNav = false;
  bool userLink = false;
  for (final Element link in doc.querySelectorAll('a')) {
    final String href = link.attributes['href'] ?? '';
    final String text = link.text.trim().toLowerCase();
    if (href.contains('/controls/') && text.contains('edit profile')) {
      editProfile = true;
    }
    if (href.contains('/login') && text.contains('log in')) logIn = true;
    // §1167 (Okami 2026-12-29 23:27 CST, PC): /login/ served
    // to a seeded active session shows the signed-in top
    // nav above the Login form. Controls/logout links only
    // render signed in; with a /user/ link they prove the
    // session even though the form below says Log In. A
    // guest login page has neither, so it never lights.
    if (href.contains('/controls/') || href.contains('/logout')) {
      strongNav = true;
    }
    if (RegExp(r'/user/[^/]+/?').hasMatch(href)) userLink = true;
  }
  if (strongNav && userLink) return true;
  return editProfile && !logIn;
}

/// Whether a FurAffinity capture page that just finished loading
/// [pageHtml] proves the cookies it holds
/// ([presentCookieNames]): the cookies must prove a session (see
/// [furAffinityCaptureHasSession]) AND the page itself must prove
/// the login (see [furAffinityCapturePageProvesLogin]). Either half
/// alone is not enough — the jar keeps the old `a` + `b` on
/// purpose, and a page that names nobody is a login form, a
/// challenge, or a logged-out load.
bool furAffinityCaptureProof({
  required Iterable<String> presentCookieNames,
  required String pageHtml,
}) {
  if (!furAffinityCaptureHasSession(presentCookieNames)) return false;
  return furAffinityCapturePageProvesLogin(pageHtml);
}

/// Whether a FurAffinity capture is complete enough to enable the
/// manual save check: non-empty `a` + `b` values and the page
/// proof of [furAffinityCapturePageProvesLogin]. `cf_clearance`
/// rides along when Cloudflare issued one, but it is not
/// required: §1132 (Okami 2026-12-28 11:16 CST, PC) signed in
/// inside the embedded page with no challenge shown, so no
/// clearance was ever minted and Confirm stayed opaque forever
/// over a real session — Hanimu, whose proof needs no
/// clearance, detected fine on the same PC. The page naming
/// the user is the session proof; a guest/login/challenge page
/// still never lights the check. Nothing saves automatically;
/// the tap re-verifies this.
bool furAffinityCaptureSessionReady({
  required Map<String, String> cookies,
  required String pageHtml,
}) {
  for (final String name in const ['a', 'b']) {
    if ((cookies[name] ?? '').isEmpty) return false;
  }
  return furAffinityCapturePageProvesLogin(pageHtml);
}

/// A parsed FurAffinity user page (`/user/:name/`).
///
/// FurAffinity user ids are UUIDs, not ints, so e1547's numeric id
/// is 0 here and the username is the identity. The avatar is read
/// from the page when present (`//a.furaffinity.net/<id>/<name>.gif`)
/// and falls back to the constructed URL. Stats come from the
/// left-column Stats table (`Views:`, `Submissions:`, `Favs:`,
/// `Comments Earned:`, `Comments Made:`, `Journals:`); the join date
/// and the title come from the `.user-title` text
/// (`Digital Artist | Registered: Apr 28, 2015 09:45`).
User furAffinityUserPage(Document doc, {required String name}) {
  final Element? authorNode = doc.querySelector(
    'userpage-nav-header username div.c-usernameBlock '
    'a.c-usernameBlock__displayName',
  );
  final String href = authorNode?.attributes['href'] ?? '';
  final String username =
      RegExp(r'/user/(.+)/').firstMatch(href)?.group(1) ?? name;

  String? avatarUrl;
  final String? avatarSrc = doc
      .querySelector('userpage-nav-avatar img')
      ?.attributes['src'];
  if (avatarSrc != null && avatarSrc.isNotEmpty) {
    avatarUrl = avatarSrc.startsWith('//') ? 'https:$avatarSrc' : avatarSrc;
  }
  avatarUrl ??= furAffinityAvatarUrl(username);

  final String? bio = doc.querySelector('div.userpage-profile')?.text.trim();

  String? levelString;
  DateTime? joinDate;
  final String titleText = doc.querySelector('.user-title')?.text.trim() ?? '';
  if (titleText.isNotEmpty) {
    final List<String> parts = titleText.split('|');
    if (parts.isNotEmpty) {
      final String title = parts[0].trim();
      if (title.isNotEmpty) levelString = title;
    }
    final RegExpMatch? registered = RegExp(
      r'Registered:\s*(.+)',
    ).firstMatch(titleText);
    if (registered != null) {
      joinDate = furAffinityParseDate(registered.group(1));
    }
  }

  final Map<String, int> stats = _userStats(doc);
  return User(
    id: 0,
    name: username,
    avatarId: null,
    avatarUrl: avatarUrl,
    about: UserAbout(bio: bio?.isEmpty ?? true ? null : bio, comission: null),
    stats: UserStats(
      createdAt: joinDate,
      levelString: levelString,
      favoriteCount: stats['Favs'],
      postUpdateCount: null,
      postUploadCount: stats['Submissions'],
      forumPostCount: null,
      commentCount: stats['Comments Made'],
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

/// The user page's Stats table as a label -> count map.
///
/// The table renders two stats per cell (`Views: 30511
/// Submissions: 1175 Favs: 25695`), and the comment labels come out
/// as `Comments Cmts Earned` / `Comments Cmts Made` (the `Comments`
/// heading plus the `Cmts Earned` sub-label), so those are
/// normalized to `Comments Earned` / `Comments Made`.
Map<String, int> _userStats(Document doc) {
  Element? table = doc.querySelector('section.userpage-left-column div.table');
  table ??= doc.querySelector('div.userpage-section-right div.table');
  if (table == null) return const {};
  final Map<String, int> stats = {};
  final RegExp line = RegExp(r'([A-Za-z ]+):\s*([\d,]+)');
  for (final RegExpMatch match in line.allMatches(table.text)) {
    String label = match.group(1)!.trim();
    if (label.startsWith('Comments Cmts ')) {
      label = 'Comments ${label.substring('Comments Cmts '.length)}';
    }
    final int? value = int.tryParse(match.group(2)!.replaceAll(',', ''));
    if (value != null) stats[label] = value;
  }
  return stats;
}

/// The message of a FurAffinity system error/message page, or `null`
/// when the page is a normal page. FurAffinity renders failures
/// (deleted submissions, disabled users, bad requests) as HTML
/// pages with a "System Error" header or a "System Message" notice
/// instead of an HTTP error. Mirrors Ceylo's `FASystemErrorPage`
/// and `FASystemMessagePage` (both June 2025, still current):
///
/// - System Error: `body > section > div.section-header` reads
///   "System Error" and the message is the `div.section-body`
///   text ("This user cannot be found…"). The old code returned
///   the header text itself ("System Error"), which said nothing.
/// - System Message: `div#standardpage > section.notice-message >
///   div.section-body` has an `h2` reading "System Message" and
///   the message is the `div.redirect-message` text (a disabled
///   account, a page pending deletion), or the
///   `div.section-body p.link-override` text when there is no
///   redirect message. The old code missed these pages entirely
///   (it only looked for a redirect starting "Error encountered"),
///   so a disabled user parsed as a normal — empty — user page.
String? furAffinitySystemMessage(Document doc) {
  final Element? errorHeader = doc.querySelector(
    'body > section > div.section-header',
  );
  if (errorHeader?.text.trim() == 'System Error') {
    final String message =
        doc.querySelector('body > section > div.section-body')?.text.trim() ??
        '';
    return message.isEmpty ? 'System Error' : message;
  }
  final Element? noticeBody = doc.querySelector(
    'div#standardpage > section.notice-message > div.section-body',
  );
  if (noticeBody?.querySelector('h2')?.text.trim() == 'System Message') {
    final String redirect =
        noticeBody?.querySelector('div.redirect-message')?.text.trim() ?? '';
    if (redirect.isNotEmpty) return redirect;
    final String override =
        noticeBody?.querySelector('p.link-override')?.text.trim() ?? '';
    if (override.isNotEmpty) return override;
  }
  final Element? redirect = doc.querySelector('div.redirect-message');
  final String redirectText = redirect?.text.trim() ?? '';
  if (redirectText.startsWith('Error encountered')) {
    return redirectText;
  }
  return null;
}

/// §329 one artist on the signed-in user's FurAffinity watch
/// list (`/controls/buddylist/`, HAR 2026-12-14: 100 artists
/// per page, `Pages (9)`, `/controls/buddylist/<page>/`).
/// [unwatchKey] is the nonce from the page's own signed Remove
/// link (§332: the action itself is a POST, not that GET link),
/// kept in memory only — never logged or persisted.
class FurAffinityWatch {
  const FurAffinityWatch({
    required this.username,
    required this.displayName,
    this.avatarUrl,
    this.unwatchKey,
  });

  final String username;
  final String displayName;
  final String? avatarUrl;
  final String? unwatchKey;
}

/// §329 parsed watch-list page: artists plus total pages.
({List<FurAffinityWatch> watches, int totalPages}) furAffinityWatchlistPage(
  Document doc, {
  required String baseUrl,
}) {
  String? absolutize(String? value) {
    if (value == null || value.isEmpty) return null;
    if (value.startsWith('//')) return 'https:$value';
    if (value.startsWith('/')) return '$baseUrl$value';
    return value;
  }

  final List<FurAffinityWatch> watches = [];
  final Set<String> seen = {};
  for (final Element item in doc.querySelectorAll('.flex-item-watchlist')) {
    final Element? userLink = item.querySelector(
      '.flex-item-watchlist-controls a[href^="/user/"]',
    );
    final String href = userLink?.attributes['href'] ?? '';
    final String username =
        RegExp(r'/user/([^/]+)/').firstMatch(href)?.group(1) ?? '';
    if (username.isEmpty || !seen.add(username.toLowerCase())) continue;
    final String displayName = userLink!.text.trim().isEmpty
        ? username
        : userLink.text.trim();
    final String? avatarSrc = item
        .querySelector('.flex-item-watchlist-avatar img')
        ?.attributes['src'];
    final String? removeHref = item
        .querySelector('a.remove-link')
        ?.attributes['href'];
    watches.add(
      FurAffinityWatch(
        username: username,
        displayName: displayName,
        avatarUrl: absolutize(avatarSrc) ?? furAffinityAvatarUrl(username),
        unwatchKey: removeHref == null
            ? null
            : Uri.tryParse(removeHref)?.queryParameters['key'],
      ),
    );
  }
  final RegExpMatch? pages = RegExp(
    r'Pages \((\d+)\)',
  ).firstMatch(doc.body?.text ?? '');
  return (
    watches: watches,
    totalPages: int.tryParse(pages?.group(1) ?? '') ?? 1,
  );
}

/// §329/§332 the watch state and nonce a FurAffinity profile
/// page itself offers for [username]: the watch button links
/// `/unwatch/<name>/?key=<nonce>` when already watching, or
/// `/watch/<name>/?key=<nonce>` when not. HAR 2026-12-14
/// (`furaffinity-watch-unwatch.har`) proves clicking it does
/// NOT GET that link: the site POSTs multipart
/// `action=watch|unwatch`, `key=<nonce>`, `format=json` to
/// `/user/<name>` and answers
/// `{success, is_watched, new_nonce}`. The nonce is scraped,
/// never constructed, and kept in memory only. Null when the
/// page offers neither button (signed out).
({bool watching, String key})? furAffinityWatchAction(
  Document doc, {
  required String username,
  required String baseUrl,
}) {
  for (final Element link in doc.querySelectorAll('a')) {
    final String href = link.attributes['href'] ?? '';
    final RegExpMatch? match = RegExp(
      r'^/(unwatch|watch)/([^/?#]+)/\?key=([^&#]+)',
    ).firstMatch(href);
    if (match == null) continue;
    if (Uri.decodeComponent(match.group(2)!).toLowerCase() !=
        username.toLowerCase()) {
      continue;
    }
    return (
      watching: match.group(1) == 'unwatch',
      key: Uri.decodeComponent(match.group(3)!),
    );
  }
  return null;
}

/// §329 one recent journal from a watched artist, from the
/// message center (`/msg/others/`, HAR 2026-12-14: 75 rows,
/// no pagination links — the recent/unread list itself).
class FurAffinityJournal {
  const FurAffinityJournal({
    required this.id,
    required this.title,
    required this.username,
    required this.displayName,
    this.published,
    this.rating = 's',
  });

  final int id;
  final String title;
  final String username;
  final String displayName;
  final DateTime? published;

  /// Local rating letter (`s`/`q`/`e`) from the row's
  /// `c-contentRating--general|mature|adult` marker.
  final String rating;
}

/// §329 parses the message-center recent-journals list:
/// each `li` row carries `/journal/<id>/` with
/// `em.journal_subject`, the author `/user/<name>/` display
/// name, a rating marker and a `popup_date` epoch. The news
/// block journal link is not a row and is skipped.
List<FurAffinityJournal> furAffinityRecentJournalsPage(Document doc) {
  final List<FurAffinityJournal> journals = [];
  final Set<int> seen = {};
  for (final Element row in doc.querySelectorAll('ul.message-stream > li')) {
    final Element? link = row.querySelector('a[href^="/journal/"]');
    final String href = link?.attributes['href'] ?? '';
    final int? id = int.tryParse(
      RegExp(r'/journal/(\d+)').firstMatch(href)?.group(1) ?? '',
    );
    if (id == null || !seen.add(id)) continue;
    final String title =
        row.querySelector('em.journal_subject')?.text.trim() ?? '';
    final Element? authorLink = row.querySelector('a[href^="/user/"]');
    final String username =
        RegExp(
          r'/user/([^/]+)/',
        ).firstMatch(authorLink?.attributes['href'] ?? '')?.group(1) ??
        '';
    if (title.isEmpty || username.isEmpty) continue;
    final String displayName = authorLink!.text.trim().isEmpty
        ? username
        : authorLink.text.trim();
    final int? epoch = int.tryParse(
      row.querySelector('.popup_date')?.attributes['data-time'] ?? '',
    );
    final String rowHtml = row.outerHtml;
    final String rating = rowHtml.contains('c-contentRating--adult')
        ? 'e'
        : rowHtml.contains('c-contentRating--mature')
        ? 'q'
        : 's';
    journals.add(
      FurAffinityJournal(
        id: id,
        title: title,
        username: username,
        displayName: displayName,
        published: epoch == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(epoch * 1000, isUtc: true),
        rating: rating,
      ),
    );
  }
  return journals;
}

/// Parses HTML text into a [Document]. Separated for tests.
Document furAffinityParseHtml(String html) => parse(html);
