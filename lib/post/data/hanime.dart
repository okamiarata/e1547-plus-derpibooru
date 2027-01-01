import 'package:e1547/post/post.dart';

/// §669 Hanime Gallery images (Okami 2026-12-17):
/// hanime.tv also has an images section —
/// `https://hanime.tv/browse/images` — next to the
/// Streaming/Video preset. `?channels=furry` is just one
/// channel/tag filter (Okami 2026-12-17): the Gallery
/// base carries no forced tag, search words become
/// channels. NSFW source behind
/// the NSFW gate, hidden silently while NSFW is off.
///
/// No API route is invented: the public browse/images
/// page itself is read and its image cards parsed. If the
/// page answers without image cards (JS wall, sign-in
/// wall, layout change), the search fails honestly asking
/// for a website session / HAR instead of faking results.
/// Guest reads the public page; the optional website
/// session rides only to hanime.tv. Sexual-minor signals
/// are hard-blocked by the shared prohibited filter.
/// §1364: a `fav:` search on Hanime images is not a
/// channel — dropping the colon word silently
/// answered Home dressed as favourites. Community
/// images have no account favourite (§669); the
/// caller answers honestly pointing at Bookmarks.
bool hanimeTagsAskFavourites(String tags) => tags
    .trim()
    .split(RegExp(r'\s+'))
    .any((word) => word.toLowerCase().startsWith('fav:'));

String hanimeImagesUrl({String tags = '', int page = 1}) {
  final List<String> channels = [
    for (final String word in tags.trim().split(RegExp(r'\s+')))
      if (word.isNotEmpty &&
          !word.contains(':') &&
          !word.startsWith('-') &&
          !word.startsWith('~'))
        word.toLowerCase(),
  ];
  final Map<String, String> params = {
    if (channels.isNotEmpty) 'channels': channels.join(','),
  };
  // §688 HAR hanime-gallery: pagination is the path
  // /browse/images/<page>?before=<cursor id>; channels
  // stack comma-separated (gallery-categories HAR).
  return Uri.https(
    'hanime.tv',
    page > 1 ? '/browse/images/$page' : '/browse/images',
    params.isEmpty ? null : params,
  ).toString();
}

String _unescape(String value) => value
    .replaceAll(r'\/', '/')
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .trim();

bool _isHanimeImage(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return false;
  final String path = uri.path.toLowerCase();
  final bool imageExt = const [
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.gif',
  ].any(path.endsWith);
  if (!imageExt) return false;
  final String host = uri.host.toLowerCase();
  // §769 (Okami 2026-12-20 00:34 CST, HAR
  // hanime-gallery): gallery images are served from
  // cu-images.image*.top, which matched none of the
  // old host words, so every card was dropped and
  // Gallery answered «without image cards».
  return host.contains('hanime') ||
      host.contains('htv-services') ||
      host.contains('cdn') ||
      host.startsWith('cu-images.') ||
      RegExp(r'^image[a-z]\.top$').hasMatch(host) ||
      host.endsWith('.image.top');
}

/// §814 (Okami 2026-12-20 14:30 CST, HAR
/// hanime-gallery): each card links the FULL image
/// (`<a href=".../x.webp">`) around a `_200` thumbnail
/// (`<img src=".../x_200.webp" width height
/// alt="Community image by <author>">`, channel in a
/// `title="Channel: #<channel>"` span). The old parser
/// kept only the thumbnail as file/sample/preview at a
/// fake 1000x1000, so the detail opened the thumbnail.
/// Now file/sample are the full image, preview the
/// thumbnail, dimensions/author/channel are the card's
/// own, and the id stays keyed to the thumbnail URL so
/// existing bookmarks keep pointing at the same post.
String _hanimeFullImage(String url) => url.replaceFirstMapped(
  RegExp(r'_200(\.(?:jpg|jpeg|png|webp|gif))$'),
  (Match m) => m.group(1)!,
);

List<Post> hanimePostsFromImagesPage(
  String html, {
  String tags = '',
  required String host,
}) {
  final List<String> channels = [
    for (final String word in tags.trim().split(RegExp(r'\s+')))
      if (word.isNotEmpty && !word.contains(':')) word.toLowerCase(),
  ];
  final Map<String, Post> byImage = {};
  void add(
    String thumb,
    String title,
    String link, {
    int? width,
    int? height,
    String channel = '',
  }) {
    final String preview = _unescape(thumb);
    if (!_isHanimeImage(preview)) return;
    final String lower = preview.toLowerCase();
    if (lower.contains('logo') ||
        lower.contains('icon') ||
        lower.contains('avatar') ||
        lower.contains('favicon')) {
      return;
    }
    // The card anchor is the full image; without one the
    // `_200` thumbnail suffix is the only difference
    // (verified in the HAR card markup).
    final String full = _isHanimeImage(_unescape(link))
        ? _unescape(link)
        : _hanimeFullImage(preview);
    if (byImage.containsKey(full)) return;
    final String ext = full.toLowerCase().split('.').last.split('?').first;
    final String author =
        RegExp(r'by\s+(\S+)\s*$').firstMatch(title)?.group(1) ?? 'hanime';
    byImage[full] = Post(
      id: preview.hashCode.abs() % 900000000 + 100000000,
      file: full,
      sample: full,
      preview: preview,
      width: width ?? 1000,
      height: height ?? 1000,
      ext: ext,
      size: 0,
      variants: null,
      tags: {
        'general': [
          'hanime',
          if (channel.isNotEmpty && channel != 'hanime') channel,
          for (final String c in channels)
            if (c != channel) c,
        ],
      },
      uploaderId: 0,
      uploaderName: author,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt: null,
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.e,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: title,
      sources: [if (link.isNotEmpty && !_isHanimeImage(_unescape(link))) link],
      pools: null,
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
  }

  for (final RegExpMatch img in RegExp(
    r'<img[^>]+>',
    caseSensitive: false,
  ).allMatches(html)) {
    final String tag = img.group(0) ?? '';
    String attr(String name) =>
        RegExp(
          '$name\\s*=\\s*"([^"]+)"',
          caseSensitive: false,
        ).firstMatch(tag)?.group(1) ??
        '';
    String src = attr('src');
    if (src.isEmpty) src = attr('data-src');
    if (src.isEmpty) {
      final String srcset = attr('srcset');
      if (srcset.isNotEmpty) {
        src = srcset.split(',').last.trim().split(' ').first;
      }
    }
    final String title = attr('alt').isNotEmpty ? attr('alt') : attr('title');
    // Nearest preceding link in the card: the full image
    // itself on the real page, a channel/image page in
    // older markup.
    final int start = img.start > 600 ? img.start - 600 : 0;
    final String before = html.substring(start, img.start);
    final Iterable<RegExpMatch> links = RegExp(
      r'href="([^"]+)"',
    ).allMatches(before);
    String link = links.isEmpty ? '' : (links.last.group(1) ?? '');
    if (link.startsWith('/')) link = 'https://hanime.tv$link';
    // Channel span right after the thumbnail.
    final int end = img.end + 600 < html.length ? img.end + 600 : html.length;
    final String channel =
        RegExp(
          r'title="Channel: #([^"]+)"',
        ).firstMatch(html.substring(img.end, end))?.group(1)?.toLowerCase() ??
        '';
    add(
      src,
      _unescape(title),
      link,
      width: int.tryParse(attr('width')),
      height: int.tryParse(attr('height')),
      channel: channel,
    );
  }
  // JSON-embedded image URLs (embedded page state): the
  // full/thumbnail pair of a card already added collapses
  // onto the same full URL instead of duplicating.
  for (final RegExpMatch match in RegExp(
    r'https:\\?/\\?/[^"\\ ]+\.(?:jpg|jpeg|png|webp|gif)(?:\?[^"\\ ]*)?',
    caseSensitive: false,
  ).allMatches(html)) {
    add(match.group(0) ?? '', '', '');
  }
  return byImage.values.toList();
}
