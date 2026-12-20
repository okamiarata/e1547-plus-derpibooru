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

/// Image cards from a browse/images page: `<img>` tags
/// (src/data-src/srcset) with their alt/title and the
/// nearest channel link, plus JSON-embedded image URLs
/// when the page carries them. Logos/icons/avatars are
/// dropped; duplicates collapse by image URL.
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
  void add(String image, String title, String link) {
    final String url = _unescape(image);
    if (!_isHanimeImage(url) || byImage.containsKey(url)) return;
    final String lower = url.toLowerCase();
    if (lower.contains('logo') ||
        lower.contains('icon') ||
        lower.contains('avatar') ||
        lower.contains('favicon')) {
      return;
    }
    final String ext = lower.split('.').last.split('?').first;
    byImage[url] = Post(
      id: url.hashCode.abs() % 900000000 + 100000000,
      file: url,
      sample: url,
      preview: url,
      width: 1000,
      height: 1000,
      ext: ext,
      size: 0,
      variants: null,
      tags: {
        'general': ['hanime', ...channels],
      },
      uploaderId: 0,
      uploaderName: 'hanime',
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
      sources: [if (link.isNotEmpty) link],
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
      if (srcset.isNotEmpty)
        src = srcset.split(',').last.trim().split(' ').first;
    }
    final String title = attr('alt').isNotEmpty ? attr('alt') : attr('title');
    // Nearest preceding channel/image link in the card.
    final int start = img.start > 600 ? img.start - 600 : 0;
    final String before = html.substring(start, img.start);
    final Iterable<RegExpMatch> links = RegExp(
      r'href="((?:https://hanime\.tv)?/[^"]*)"',
    ).allMatches(before);
    String link = links.isEmpty ? '' : (links.last.group(1) ?? '');
    if (link.startsWith('/')) link = 'https://hanime.tv$link';
    add(src, _unescape(title), link);
  }
  // JSON-embedded image URLs (embedded page state).
  for (final RegExpMatch match in RegExp(
    r'https:\\?/\\?/[^"\\ ]+\.(?:jpg|jpeg|png|webp|gif)(?:\?[^"\\ ]*)?',
    caseSensitive: false,
  ).allMatches(html)) {
    add(match.group(0) ?? '', '', '');
  }
  return byImage.values.toList();
}
